# Getting started

## 1. Put it somewhere

Copy the folder to the disk that will hold the mirror (a USB stick, an external drive), or anywhere you like. Settings, logs and the archive default to the folder you choose during setup.

Use **exFAT or NTFS** for the target disk. FAT32 cannot hold files over 4 GB and has coarse timestamps; MirrorStick works but warns you.

## 2. Install 7-Zip (once)

```
powershell -ExecutionPolicy Bypass -File tools\Install-7zip.ps1
```

This downloads the official 7-Zip release, checks it against a SHA-256 pinned in the script and extracts `7za.exe` into `tools\`. If 7-Zip is already installed on the PC, MirrorStick finds it by itself and you can skip this.

## 3. First start

Double-click `MirrorStick.cmd` (it opens Windows Terminal if present, otherwise a normal console). A short wizard asks:

| Question | Notes |
|---|---|
| Name | shown in the banner and window title |
| Company or team | optional, shown next to the name |
| Source folder | what to mirror; a network path or a local folder |
| Storage folder | where the mirror and archive go; empty = next to the program |
| Encrypt archives | recommended |
| Password source | ask each run, environment variable, or stored in the config |
| Logo | on/off, the PNG path, whether dark parts become light grey |
| Theme | pick one; `B` switches later |
| Machine guard | off by default, see [GUARD.md](GUARD.md) |

Nothing here is required: press Enter to accept the default shown in brackets.

## 4. Daily use

```
plan      what would change? (nothing is written)
sync      do it
zips      list the archive
```

If a run is interrupted, just start it again.

## 5. Getting an old file back

```
zips                       find the run
ziplist 3 budget           what is in zip 3 whose path contains "budget"
extract 3 budget           restore those files into a _RESTORED folder
```

You need the archive password. If you lose it, the archived versions cannot be opened.

## 6. Without the console

`MirrorStick-sync.cmd` runs a sync and pauses; `MirrorStick-plan.cmd` shows the plan. Both use the same settings, so they work as scheduled tasks or desktop shortcuts. For unattended runs set the password mode to `env` and define `MIRRORSTICK_PASSWORD`.
