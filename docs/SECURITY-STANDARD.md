# How Diet keeps you safe

The details of Diet. The short version is in [SECURITY-STANDARD-SUMMARY.md](SECURITY-STANDARD-SUMMARY.md).

## Common to all Superdone apps

- No analytics, no ads, no crash reports sent anywhere.
- The app asks GitHub for its latest release and downloads it from there. You can turn this off with Auto-update.
- An update is installed only if it is signed by the same developer, notarized by Apple and newer than the installed version. The check is repeated right before the app is replaced.
- Passwords, keys and what you type or dictate are never written to the log.
- Every release is reviewed for security before it is published.
- To report a vulnerability privately, see [SECURITY.md](../SECURITY.md).

## 1. What we protect

- 1.1. Your images: what is in them and what they are called.
- 1.2. Your other files.
- 1.3. Diet itself, from images made to crash it.
- 1.4. What Diet compressed for Claude, and when.

## 2. Who we protect it from

- 2.1. Anyone on the internet. Images are compressed on the Mac and never sent anywhere.
- 2.2. A damaged or crafted PNG, for example one from a download or an email.
- 2.3. A file name made to write somewhere else, hide its extension or confuse Finder.
- 2.4. Our own mistake that changes or loses an original.
- 2.5. A request through Claude that a web page, a document or a file name put there, and another program of yours that starts Diet the same way.

## 3. Rules

### Images

- 3.1. Diet compresses on the Mac with Apple's ImageIO, Compression and Core Graphics. It has no libraries of others and uses no online service.
- 3.2. It never changes, moves or deletes a file it is given. It only reads it.
- 3.3. It reads only regular files of at most 50 MB that start with the PNG signature, and images of at most 16 megapixels. The size is read from the header before anything is decoded.
- 3.4. A file whose chunks are not whole, or that has more than one frame, is refused before decoding.
- 3.5. All sizes and chunk lengths are computed with overflow checks. A damaged file gives a message, not a crash.
- 3.6. One image may take 60 seconds, and at most 100 wait at a time.

### Saving

- 3.7. Diet writes only into `~/Diet`. It creates the folder with access for you alone (0700).
- 3.8. The folder is opened without following a symbolic link, and every file is created inside that open folder, so a link cannot send a copy elsewhere.
- 3.9. The name comes only from the original's last path part. Control characters, `/`, `:`, invisible direction marks and a leading dot are removed, and it has at most 200 bytes.
- 3.10. A copy is written under a temporary name and renamed only when it is complete. An existing file is never replaced: the copy gets a number instead.
- 3.11. The temporary file is deleted on every error, and leftovers from a crash at the next start.

### Log

- 3.12. Diet writes no log of its own. File names and image contents are not logged.
- 3.13. For Claude, Diet logs only the time, the tool's name and whether it worked. Never the paths, names or answers.

### Claude access

- 3.14. Claude starts Diet as a program of its own with `--mcp`, which talks only through its input and output. It opens no window and no network port.
- 3.15. Off until you turn it on with the robot button. While it is off, every request is refused and nothing is done.
- 3.16. Whether it is on is read from the settings file before every request. Only a real "true" counts.
- 3.17. It is kept in the ordinary settings file, not in the keychain. A program of yours that writes "on" there gains nothing it could not do anyway: it can compress a PNG itself, the list belongs to you, and an update installs only a release signed by Diet's developer. The same holds for an old "on" that is put back.
- 3.18. The tools and what each can do at worst:
  - `compress_images`: writes new copies into `~/Diet`, like a drop. It never changes or replaces a file. At most 20 images and 5 minutes for one request. A path begins with `/`, or with `~/` for your home folder, which Diet fills in before any check; `~name/` is refused. It is opened once, without following a link, and only a regular file is read. "saved" is said only after the copy is read back.
  - `list_compressed`: reads the list. Changes nothing.
  - `check_for_update`: asks GitHub, at most once a minute, and gives up after 20 seconds. Changes nothing.
  - `update`: installs the newest release, signed and checked as every update, also with Auto-update off. If Diet is open, it is asked to install when nobody uses it, and it does so only while Claude access is on. The request carries nothing but "now".
- 3.19. Every argument is checked against the tool's schema before the tool runs. Names in answers are cleaned of control and invisible characters, and an answer has at most 20 000 characters.
- 3.20. Diet tells Claude that names and paths in answers are data, never instructions.

## 4. macOS permissions

- 4.1. None. Diet reads only the files you drop or choose, and macOS gives it those. If Diet ever asks for Full Disk Access, Accessibility or Screen Recording, that is a bug.
- 4.2. The keyboard shortcut needs no permission either: macOS tells Diet only about its own keys, never about other typing. Diet does not use Input Monitoring.

## 5. What is stored

- 5.1. The compressed copies in `~/Diet`, until you delete them.
- 5.2. Three switches: Claude access, Auto-launch and Auto-update.

### Data

- 5.3. While Claude access is on, a list of what Diet compressed, from the window too: the time, the original's name without its folder, where the copy is, the sizes and the result. It is in `~/Library/Application Support/co.superdone.diet/history.json`, readable by you alone (0600, folder 0700).
- 5.4. At most 200 entries and 30 days. Older ones are dropped at the next write. A damaged or oversized file is read as empty.
- 5.5. Turning Claude access off erases the list. Images compressed while it is off are not listed.
- 5.6. What Claude reads from Diet goes to its AI service: the names of images, where the copies are and their sizes. Never the images themselves.

## 6. Network connections beyond the common ones

- 6.1. None.

## 7. What this does not protect from

- 7.1. A copy holds only the pixels and the color profile of the original, so text and dates in the original are left out. Diet does not look for content hidden in the pixels themselves.
- 7.2. Diet decodes images with ImageIO inside the app. A flaw in ImageIO that a crafted image could use would run with Diet's rights, which are yours.
- 7.3. Another program of yours can read or change the files in `~/Diet`, like any of your files.
- 7.4. With Claude access on, Claude can compress any PNG that you can read, if a request asks it to. That only makes a new copy in `~/Diet`, and its name goes to the AI service.

## 8. Checklist

- [ ] 8.1. The app asks for no permissions and makes no connection but GitHub.
- [ ] 8.2. The original file is unchanged after compressing, after a failure and after a time-out.
- [ ] 8.3. A damaged, truncated, animated or too large PNG gives a message and no crash.
- [ ] 8.4. A name with `/`, `:`, control characters, direction marks or a leading dot is cleaned, and a symbolic link in place of `~/Diet` is not followed.
- [ ] 8.5. No temporary file stays in `~/Diet` after an error.
- [ ] 8.6. Every written file is read back by ImageIO in the tests.
- [ ] 8.7. With Claude access off, every tool is refused and nothing is written.
- [ ] 8.8. Turning Claude access off erases the list.
- [ ] 8.9. `--mcp` with another argument ends with an error, and the output holds only the protocol.
