# Changelog

## 0.1.0

First release.

- One-way sync with new/changed detection, move and rename detection, safety stops and interruption recovery.
- AES-256 encrypted zip archive of every replaced or removed file, with a listing inside each zip.
- Long-path support (over 260 characters) in Windows PowerShell 5.1 and PowerShell 7.
- First-run setup wizard: name, company, source, storage, encryption, logo, theme, guard.
- Six themes, switch with the `B` key; custom banners; optional sharp Sixel logo with colour-block fallback.
- Plugins (off by default), user commands, hooks for sync events.
- Optional machine guard with a STOP screen and opt-in visit record.
- Console with archive browsing and restore, log, space, health check.
- `tools\Install-7zip.ps1` (pinned SHA-256), `tools\leak-scan.ps1`, test suites for both shells.
