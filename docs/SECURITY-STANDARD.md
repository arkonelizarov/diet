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

## 2. Who we protect it from

- 2.1. Anyone on the internet. Images are compressed on the Mac and never sent anywhere.
- 2.2. A damaged or crafted PNG, for example one from a download or an email.
- 2.3. A file name made to write somewhere else, hide its extension or confuse Finder.
- 2.4. Our own mistake that changes or loses an original.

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

## 4. macOS permissions

- 4.1. None. Diet reads only the files you drop or choose, and macOS gives it those. If Diet ever asks for Full Disk Access, Accessibility or Screen Recording, that is a bug.
- 4.2. The keyboard shortcut needs no permission either: macOS tells Diet only about its own keys, never about other typing. Diet does not use Input Monitoring.

## 5. What is stored

- 5.1. The compressed copies in `~/Diet`, until you delete them.
- 5.2. Two switches: Auto-launch and Auto-update. There is no history of files.

## 6. Network connections beyond the common ones

- 6.1. None.

## 7. What this does not protect from

- 7.1. A copy holds only the pixels and the color profile of the original, so text and dates in the original are left out. Diet does not look for content hidden in the pixels themselves.
- 7.2. Diet decodes images with ImageIO inside the app. A flaw in ImageIO that a crafted image could use would run with Diet's rights, which are yours.
- 7.3. Another program of yours can read or change the files in `~/Diet`, like any of your files.

## 8. Checklist

- [ ] 8.1. The app asks for no permissions and makes no connection but GitHub.
- [ ] 8.2. The original file is unchanged after compressing, after a failure and after a time-out.
- [ ] 8.3. A damaged, truncated, animated or too large PNG gives a message and no crash.
- [ ] 8.4. A name with `/`, `:`, control characters, direction marks or a leading dot is cleaned, and a symbolic link in place of `~/Diet` is not followed.
- [ ] 8.5. No temporary file stays in `~/Diet` after an error.
- [ ] 8.6. Every written file is read back by ImageIO in the tests.
