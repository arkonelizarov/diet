# Development

You need Xcode and `brew install xcodegen`. Put your team into `Config/Local.xcconfig` (see `Config/Signing.xcconfig`).

| Command | What it does |
| --- | --- |
| `scripts/build.sh` | Builds the app. Add `--install` to copy it to Applications, `--unsigned` to build without an Apple account. |
| `scripts/build.sh --test` | Runs the tests. They write only into temporary folders and never touch `~/Diet`. |
| `scripts/test-mcp-process.sh` | Part of `--test`. Builds a stand-in program from `MCP.swift` and the core, and checks the processes for real: SIGKILL, SIGINT and SIGTERM in the middle of an action, a closed input, three writers of one list, nothing but protocol on stdout. It starts no app. |
| `scripts/screenshot.sh OUTPUT.png [dark] [working] [done] …` | Draws the window off screen with made-up data. The options are listed in `scripts/screenshot/main.swift`. |
| `scripts/build.sh --release` | Signs, notarizes and writes `build/Diet.dmg`, which people download, and `build/Diet.zip`, which updates use. Both hold the same app, and a release needs both. Keep `symbols/<build number>`: only with it can a crash report be read. |

## Architecture

Diet is one app in the menu bar, with the person's own rights. It has no libraries of others: only Apple's ImageIO,
Compression and Core Graphics. Claude Code may start the same app as a program of its own with `--mcp`: no icon and no
window, it talks through its input and output and does its work with the same code as the window.

```mermaid
flowchart LR
    Person["The person"] -- "drops PNG files" --> App["Diet.app<br>the person's own rights"]
    App -- "reads" --> Files["The dropped files"]
    App -- "writes new copies" --> Folder["~/Diet"]
    App -- "shows the new copies" --> Finder
    App <-- "Auto-update, Auto-launch" --> Store["Diet's settings"]
    App -- "new releases" --> GitHub
    Claude["Claude Code"] -- "stdin and stdout" --> MCP["Diet --mcp<br>the same rights"]
    MCP -- "reads, writes new copies" --> Folder
    MCP -- "the list, while access is on" --> History["history.json"]
    App -- "the list, while access is on" --> History
    MCP -- "update now, no content" --> App
    MCP -- "new releases" --> GitHub
```

**Parts.** The window knows `AppModel`, `AppModel` knows the core, and the core knows neither.

| Part | What it does |
| --- | --- |
| `DietApp`, `PanelView` | The icon, the window and what is in it, and dropping files on either |
| `Logo` | The app icon and the menu bar mark, drawn by code. In the menu bar a plump picture file slims down to an hourglass while images are compressed and shows a check mark for a few seconds when they are done; with Reduce Motion it does not move |
| `JumpRope` | The window while images are compressed: the file of the logo skips rope, gets slimmer as the images are done and shakes off coloured pixels; with Reduce Motion it stands still, already slim |
| `Shortcut` | The keys that open the window from any app, ⌃⌥⌘D at first. The same as in Freeport. Registered with `RegisterEventHotKey`, so macOS tells Diet only about these keys and no permission is needed; `SystemKeys` checks that macOS does not use them |
| `AppModel` | The queue of dropped files, the messages and the switches |
| `Batch`, `DropCheck` | The progress and the result of one drop in words and numbers; what files dragged over the window look like, by their names |
| `DietFile` | The file of the logo in the window: plain, squeezing, with a check mark or a cross |
| `Batch` | Counts the files of one drop and words the progress and the result |
| `Job` | One file: checks it, reads it, compresses it and saves the copy, within a time limit |
| `Picture` | Checks a PNG and decodes it into pixels |
| `Quantizer` | Chooses at most 256 colors and gives each pixel one of them |
| `PNGWriter` | Writes a PNG with a palette |
| `Compressor` | Decides between the palette copy, a plain lossless copy and none at all |
| `Output` | Names the copy and saves it into `~/Diet` |
| `OneCopy` | Lets only the copy that was started last run, for example not also one from Downloads |
| `Updater` | Looks for a new version and installs it. `UpdateSteps` are the steps of every update, for the app and for `--mcp` |
| `MCP` | The protocol with Claude: reading lines, checking arguments, answering, the second process that outlives Claude's signals. The same file in all Superdone apps written in Swift; it knows nothing about Diet |
| `ClaudeTools` | `ClaudeAccess`, whether Claude may use Diet, and `DietTools`, the four tools and their answers |
| `ClaudeMode` | Diet as Claude starts it: the tools wired to `Job`, `History` and `UpdateSteps` |
| `ClaudeUpdate` | `check_for_update` and `update`: asks the open app, or installs when Diet is closed, and looks at everything again under the update lock right before replacing |
| `History` | The list of what Diet compressed, kept only while Claude access is on |
| `FileLock` | One writer at a time for the list and for an update, across processes |
| `Sources/DietCore` | Everything that can be decided and tested without a window or the real Mac |

**Process.** A person starts Diet, or macOS at login. Nothing starts it again if it ends; files that were waiting are then simply
not compressed, and the originals are never touched. After an update, a short `/bin/sh` script waits for the old copy to end and
opens the new one.

**Data.** Diet never changes or moves a file it is given. It only reads it, and writes a new file into `~/Diet`.

| What | Where |
| --- | --- |
| The compressed copies | `~/Diet`, made by Diet with access for this person only (0700). Kept until the person deletes them |
| `autoUpdate` | `~/Library/Preferences/co.superdone.diet.plist`. Whether new versions are installed |
| `autoLaunch` | The same file. That Auto-launch was set once. Its real state is always asked from macOS |
| `shortcut` | The same file. The keys that open the window, as JSON; empty when turned off, missing for ⌃⌥⌘D. Unreadable data turns the shortcut off |
| `claudeAccess` | The same file. Whether Claude may use Diet; only a real `true` counts. Read again before every request |
| `claudeConnectShown` | The same file. That Show How was pressed, so "Now connect Claude to Diet" is not shown again. Removed whenever access is turned on or off |
| The list for Claude | `~/Library/Application Support/co.superdone.diet/history.json` (0600, folder 0700), with `history.lock` and `update.lock` beside it. At most 200 entries and 30 days; erased when access is turned off |

Other programs of the same person can change the settings file too, so nothing in it is trusted: a missing or wrong value counts
as the default. Time Machine backs up both the folder and the file.

**Network.** Only GitHub. Diet asks `github.com/<owner>/<repository>/releases/latest` where it leads, reads the version from that address and
does not go there. The download starts at `github.com` too, and GitHub sends it on to its file server. `api.github.com` is not used: without an
account it answers 60 questions an hour for everybody behind one address together. Images never leave the Mac.

**Temporary files.** A copy is first written as `.diet-<random>` inside `~/Diet` and then renamed in one step, so a half-written image never has
a real name. Diet deletes the temporary file on every error, and leftovers from a crash at its next start, if they are older than ten minutes: a newer one may be written by `--mcp` right then. An update is downloaded and unpacked in
`Diet-update-…` in the person's own temporary folder, which is removed after the update and after every failure.

**From start to end.** Of several copies only the one started last stays. Diet turns Auto-launch on at the very first start, but not while it runs
from the disk image: then it asks to be moved. It removes leftover temporary files from `~/Diet`. Dropped files wait in a queue of at most 100 and
are compressed one after another; the window shows "Slimming down… 3 of 10", and files dropped meanwhile join the count. When the queue is
empty, Finder opens `~/Diet` once, with all new copies selected, and the window shows the size before and after, the saving in percent and
how many were skipped, with a cross to clear it. A file name has a line of its own and only it is shortened, in the middle so its ending shows; what is said about the file is always whole. A minute after the last drop is done, the result or the problem goes away by itself; a new drop starts the minute again, and nothing goes away while images are compressed. While files are dragged over the window, `DropCheck` judges them by the ending of their names only, reading nothing
from them: if none is a PNG, the drop is refused before it is let go. Every file is checked again when it is compressed. A folder is skipped like any file that is not a PNG; Diet does not look inside. A minute after the start, and then
every hour, Diet looks for an update. It installs one only while it compresses nothing and its window is closed or untouched for five minutes, and only if both its version and its build number are higher than those of the installed app. The version is shown as Apple writes it, "0.1.1 (2)": the number in brackets counts every release of Diet and never goes back.

**Where data from others is checked.**

| From | Checked in |
| --- | --- |
| Files dragged over the window | `Batch.swift` (`DropCheck`: names only, nothing is read) |
| A dropped file, or a path from Claude | `Job.swift` (opened once without following a link, a regular file, at most 50 MB, a time limit), then `Picture.swift` (signature, size from the header, whole chunks, one frame) |
| A message from Claude | `MCP.swift` (line length, JSON-RPC, protocol version, the tool's schema), then `ClaudeTools.swift` |
| The list | `History.swift` (no link, a regular file, at most 256 KB, otherwise empty) |
| "Update now" from another process | `AppModel.swift`: followed only while Claude access is on, and installs only what any update would |
| The file name | `Output.safeStem` |
| Its own settings | `AppModel.swift`, `AutoLaunch.swift` |
| GitHub's answer | `Release.swift` |
| The download | `Download.swift` and `Unpack.swift`, then `Signature.swift` and the version, twice |

**Like the other Superdone apps.** `Unpack` is the same file in all of them, and `Reopen`, `Version`, `AutoLaunch` and `Updater` work the same way.

**Decisions that are hard to undo.**

- Diet writes its own PNG files. ImageIO can write a PNG with a palette, but refuses one with transparency, and most images that people
  compress have some. The writer is small and tested: every file it writes is read back by ImageIO.
- No libraries of others, such as libimagequant or pngquant. Their quality is a little higher, but each would need its own security review, its
  own updates and a license of its own (libimagequant is GPL). Diet's own quantizer is near enough for images from the screen and design tools.
- No helper process (XPC) to decode images. A damaged file would crash a helper instead of the app, but ImageIO already runs in every app, and Diet
  checks each file before ImageIO reads it. If a crash in ImageIO ever shows up, a helper is the next step.
- One folder, `~/Diet`, and no setting for it. The person always knows where the copies are.
- `--mcp` compresses by itself instead of handing files to the open app. The app then never takes a path from another process,
  and Claude does not need Diet to be open. Only "update now" goes to the open app, without content.
- Claude access is kept in the ordinary settings, not the keychain: writing "on" there gives a program nothing it cannot do
  itself (see the security standard, 3.17).

## How it works

The compression is explained for readers outside the code in [How Diet compresses a PNG](HOW-IT-COMPRESSES.md).

- **Checks before decoding.** A file must be a regular file of at most 50 MB with the PNG signature. Its width and height are read from the first
  chunk, and an image of more than 16 megapixels is refused before anything is decoded. All chunks must be whole up to the last one, and an
  animated PNG is refused.
- **Pixels.** ImageIO decodes the image into 8-bit RGBA. A color profile in the file is kept; without one the image is taken as sRGB.
- **Colors.** An image with at most 256 colors keeps them exactly. Otherwise Diet counts the colors in 2^19 boxes, splits them by median cut into
  256 and refines them with three rounds of k-means. If any pixel is fully transparent, one color is fully transparent.
- **Dithering.** Floyd–Steinberg at 80 % strength hides banding in gradients without much noise.
- **Writing.** Bit depth 1, 2, 4 or 8, as few as the palette needs. Colors with transparency come first, so the `tRNS` chunk is short. The image data
  is compressed with Apple's Compression framework (raw deflate) and given the zlib header and Adler-32 checksum by hand.
- **Quality.** Diet measures the error of the palette without dithering as PSNR. Below 32 dB the palette copy would show visible changes, so Diet
  writes the image losslessly instead. 32 dB was chosen on 22 test images: screenshots, icons, logos and a photo all passed above 36 dB, and images
  with soft gradients over many colors fell below 32. A copy is kept only if it is at least 5 % smaller than the original.
- **Names.** The copy gets the original's name, without path, control characters, `/`, `:`, invisible direction marks or a leading dot, and at most
  200 bytes. If the name is taken, Diet adds a number: `logo 2.png`. It never replaces a file in `~/Diet`.
- **Saving.** `~/Diet` is opened once without following a symbolic link, and every file is created and renamed inside that open folder, so a link
  cannot send a copy elsewhere.
- **Time.** One image may take 60 seconds. A photo of 2048 by 2048 pixels took about one second on a Mac with M3, most screenshots and icons less than a third of a second.
- **Memory.** The largest image, 4000 by 4000 pixels, took 2.9 seconds and at most 136 MB on a Mac with M3. Half of that is Diet's own copy of the pixels (64 MB); the other half is the picture as macOS unpacks it, which lives only while Diet copies it. The copy is drawn in bands of 256 rows: drawn at once, macOS adds a converted copy of the whole picture, and the same image needed 196 MB. The pixels are let go before the new file is written.
- **The window** stays open when you click elsewhere, like Freeport's, because files are dragged into it from other apps. Escape or a click on
  the icon closes it. It opens when a person opens Diet, but not at login or after an update.
