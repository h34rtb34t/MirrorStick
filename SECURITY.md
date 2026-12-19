# Security

## What is protected

- **Archived versions** are encrypted with AES-256 (7-Zip) when `archive.encrypt` is on. The strength is the password you choose.
- **The source** is opened read-only by the sync.
- **The 7-Zip download** in `tools\Install-7zip.ps1` is verified against a pinned SHA-256 before it is used.
- The guard passphrase is stored as a salted SHA-256 hash.

## What is not protected

- **The mirror itself is a plain copy.** Anyone with the disk can read it. Use BitLocker To Go (or similar) if the disk can be lost.
- **`archive.passwordMode: config`** stores the archive password in plain text in `config\mirrorstick.json`.
- **The machine guard is not a security boundary.** See [docs/GUARD.md](docs/GUARD.md).
- **Plugins and `commands\*.ps1` run with your rights.** Read them first.
- Zip file names are visible without the password in some 7-Zip modes; do not put secrets in file names.

## Reporting a vulnerability

Please open a private security advisory on the repository (Security tab, "Report a vulnerability"). Do not post details in a public issue. Include the version (`version` in the console) and steps to reproduce.

## Supported versions

The latest release receives fixes.
