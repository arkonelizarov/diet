# How Diet keeps you safe, in short

The details are in [SECURITY-STANDARD.md](SECURITY-STANDARD.md).

## Common to all Superdone apps

- No analytics, no ads, no crash reports sent anywhere.
- The app asks GitHub for its latest release and downloads it from there. You can turn this off with Auto-update.
- An update is installed only if it is signed by the same developer, notarized by Apple and newer than the installed version. The check is repeated right before the app is replaced.
- Passwords, keys and what you type or dictate are never written to the log.
- Every release is reviewed for security before it is published.
- To report a vulnerability privately, see [SECURITY.md](../SECURITY.md).

## 1. What we protect

- 1.1. Your images and your other files.

## 2. How it is protected

- 2.1. Images are compressed on your Mac and never sent anywhere.
- 2.2. Diet never changes your original. It writes a new copy into `~/Diet` and nowhere else.
- 2.3. Damaged or oversized images are refused before they are decoded.
- 2.4. Claude can use Diet only after you turn Claude access on, and only to make new copies, read the list and update Diet.

## 3. What is stored

- 3.1. The compressed copies in `~/Diet`, and three switches.
- 3.2. While Claude access is on, a list of what Diet compressed in the last 30 days. Turning it off erases the list. Image names from it go to Claude's AI service.

## 4. Permissions

- 4.1. None.

## 5. Network connections

- 5.1. None besides GitHub, as described above.

## 6. What this does not protect from

- 6.1. Diet decodes images with Apple's ImageIO. A flaw in ImageIO would affect Diet as it affects other apps.
