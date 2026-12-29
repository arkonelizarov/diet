<div align="center">

<img src="docs/icon.png" width="128" alt="Diet icon: a picture file with a waist like an hourglass, smiling">

# Diet

**Lighter PNGs, same look.**

Drop a PNG on Diet, and a much smaller copy appears in Finder.

### [Download for Mac](https://github.com/arkonelizarov/diet/releases/latest/download/Diet.dmg)

<img src="docs/screenshot.png" width="410" alt="The Diet window after compressing logo.png: the file went from 18 KB to 7 KB, −61%, 11 KB lighter, with a button to clear it, and the folder, keyboard shortcut, Claude access, Auto-launch, Auto-update and Quit buttons below">

</div>

Diet is a free, open-source Mac app that compresses PNG images right on your Mac, like TinyPNG but offline. It lives in the
menu bar and is made for designers, developers and anyone who puts images on the web.

## What it does

Diet reduces a PNG to at most 256 well-chosen colors, so the file often shrinks to less than half its size and looks the same.
Transparency is kept.

Your original stays as it is. The small copy goes to the `~/Diet` folder, and Finder opens it with the new file selected,
ready to drag wherever you need it. The window shows the size before and after, and how much lighter it got.

While you drag files over the window, it already tells you whether they will do: images that are not PNG are refused
before you let go.

Drop many images at once, and Diet compresses them one after another, showing how far it is. At the end Finder
opens once, with all the new files selected, and Diet tells you how much smaller they got and how many files it
skipped. Folders are not searched: drop the images themselves.

If a picture would visibly change, Diet keeps every color and only removes what the file does not need. If it cannot make a
file smaller, it says so and writes nothing.

How it picks the colors, checks the result and writes the file, step by step: [How Diet compresses a PNG](docs/HOW-IT-COMPRESSES.md).

## Get started

1. [Download Diet](https://github.com/arkonelizarov/diet/releases/latest/download/Diet.dmg), open it and drag Diet to Applications. Then open Diet.
2. Click its icon in the menu bar, or press ⌃⌥⌘D in any app. Click the keyboard at the bottom of the window to choose other keys or turn them off.
3. Drop PNG images into the window or onto the icon. Or click the window to choose them.

Diet needs a Mac with Apple silicon and macOS 14 or later.

To remove it, quit Diet and move it to the Trash. Your copies stay in `~/Diet`, and a small settings file in `~/Library/Preferences`.

## Use with Claude

Claude Code can compress images with Diet, tell you where the copies are, list what Diet compressed and update Diet.
Everything still happens on your Mac.

1. Click the robot at the bottom of the Diet window to turn on Claude access. It is off until you do.
2. In Terminal, run:

```bash
claude mcp add --scope user diet -- /Applications/Diet.app/Contents/MacOS/Diet --mcp
```

3. Ask Claude, for example: "Compress the PNGs on my Desktop with Diet and tell me where they are."

What Claude reads goes to its AI service, such as image names and where the copies are, never the images themselves.
While access is on, Diet keeps a list of what it compressed for the last 30 days, at most 200 images, so Claude can
answer what was done. Turning access off erases that list and makes every request fail until you turn it on again.
After an update, reconnect Diet to use the new version: type `/mcp` in Claude Code, or quit and reopen the Claude app.

Step-by-step help, with what to do if Claude does not find Diet: [superdone.co/diet#claude](https://superdone.co/diet#claude).
The Show How button in the Diet window opens the same page.

What each tool does is listed in [docs/mcp-tools.json](docs/mcp-tools.json).

## Questions

**What does it cost?**
Nothing. There is no trial, no subscription, no account and no limit on the number of images.

**Does it work offline?**
Yes. Images are compressed on your Mac and never uploaded. Diet goes online only to ask GitHub for new versions. It has no
ads and no tracking.

**How is it different from TinyPNG?**
It works the same way, by choosing a smaller set of colors, but on your Mac. You do not upload anything and need no API key.

**Does it change my original?**
No. Diet only reads it and writes a new copy into `~/Diet`. If a copy with that name exists, the new one gets a number.

**Which images does it take?**
PNG images up to 16 megapixels and 50 MB, many at once. Animated PNGs are not supported, and neither are JPEG or other formats yet.

**Why did an image not get smaller?**
Photos with smooth gradients need many colors. Diet then keeps them all, and if that does not save at least 5 %, it leaves
the image alone and tells you it is already small.

**Does it need any permissions?**
No. Every release passes its tests and a separate security review before it reaches you.

---

<sub>[How it compresses](docs/HOW-IT-COMPRESSES.md) · [How Diet keeps you safe](docs/SECURITY-STANDARD-SUMMARY.md) · [For developers](docs/DEVELOPMENT.md) · [MIT License](LICENSE) · Icons by [Lucide](https://lucide.dev) (ISC)</sub>
