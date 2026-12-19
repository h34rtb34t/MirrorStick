# MirrorStick

A one-way folder mirror for Windows with a safety net. It copies a source folder (a network share, a work drive, anything) onto a USB stick or any other disk, and **never writes to the source**. Anything that changes or disappears is not overwritten or deleted blindly: the old version goes into an **AES-256 encrypted zip** first, so every earlier state of your files stays recoverable.

It runs in Windows PowerShell 5.1 and PowerShell 7, needs no installer and no admin rights, and everything about it is yours to change: your own name, your own logo (or none), your own colours, plugins and commands.

```
 MirrorStick  ·  one-way mirror with a safety archive
 ----------------------------------------------------------------------
 [ SOURCE ]    D:\Work\Projects        reachable
 [ MIRROR ]    E:\Mirror               exFAT   free 112 GB
 [ LAST RUN ]  2026-12-19 14:08   OK   12 new, 3 changed, 1 removed
 [ ARCHIVE ]   41 zip(s), 2.3 GB   AES-256
 ----------------------------------------------------------------------
 > sync  ·  plan  ·  status  ·  help  ·  b
```

## What it does

- **One-way.** The source is only ever read.
- **Copies new and changed files.** Everything else is left alone.
- **Archives before it replaces or removes.** One encrypted zip per run, with a listing inside, kept as long as you like.
- **Detects moves and renames** (same name/size/time, or same size/time) so a renamed folder is not copied twice and not archived.
- **Safety stops.** It refuses to run when the source does not answer, is empty, or has far fewer files than the mirror (default: under 80%). Nothing is touched when it stops.
- **Long paths** over 260 characters work, in both PowerShell versions.
- **Interruption-safe.** Files are copied under temporary names and renamed at the end; a half-finished run is cleaned up on the next start.
- **Your look.** Several banner themes (switch with the `B` key), an optional logo drawn sharply in Windows Terminal 1.22+ (Sixel) or with colour blocks elsewhere.
- **Extensible.** Plugins (off by default), your own commands, your own themes.
- **Optional machine guard** (off by default) that only lets registered computers run it.

## Quick start

1. Download or clone this folder to the disk you want to mirror onto (or anywhere, and point it at the disk).
2. Get 7-Zip once (a small download from the official 7-Zip releases, checked against a pinned SHA-256):
   ```
   powershell -ExecutionPolicy Bypass -File tools\Install-7zip.ps1
   ```
3. Double-click `MirrorStick.cmd`. The first start asks a few questions (see below).
4. Type `plan` to see what a sync would do, then `sync`.

First-run questions: the name shown on the banner, your company or team (optional), the **source folder**, where the mirror and archive live, whether to encrypt archives and how to supply the password, whether to show a **logo** (and which PNG), the theme, and whether to turn on the machine guard. Every answer can be changed later with `setup` or `config`.

## Commands

`sync`, `plan`, `status`, `zips`, `ziplist`, `extract`, `log`, `space`, `source`, `theme`, `plugins`, `setup`, `config`, `check`, `hide`, `eject`, and more. See [docs/COMMANDS.md](docs/COMMANDS.md).

## Documentation

| | |
|---|---|
| [Getting started](docs/GETTING-STARTED.md) | install, first run, daily use |
| [Configuration](docs/CONFIG.md) | every setting |
| [Plugins](docs/PLUGINS.md) | write your own add-ons |
| [Themes](docs/THEMES.md) | colours, layouts, custom banners |
| [Commands](docs/COMMANDS.md) | the console, and adding your own |
| [Machine guard](docs/GUARD.md) | restrict it to your computers (read the limits) |
| [How it works](docs/HOW-IT-WORKS.md) | the sync algorithm and the safety rules |
| [Security](SECURITY.md) | what is and is not protected |
| [Contributing](CONTRIBUTING.md) | tests, style, the privacy check |

## Requirements

- Windows 10 or 11, Windows PowerShell 5.1 (built in) or PowerShell 7.
- 7-Zip's `7za.exe` for the archive (installed into `tools\` by `tools\Install-7zip.ps1`, or any 7-Zip already on the PC).
- Windows Terminal 1.22 or newer for the sharp Sixel logo (optional; other consoles get colour blocks).

## Testing

```
pwsh -File tests\run-all.ps1
```

Runs the sync engine and every feature under both PowerShell versions on throw-away folders. It never touches a real source.

## Privacy

MirrorStick ships with no personal or company data, sends nothing anywhere, and stores its settings next to the program in `config\` (which is git-ignored). `tools\leak-scan.ps1` checks a tree, binaries and git history for personal data before you publish a fork of your own.

## License

MIT. See [LICENSE](LICENSE).
