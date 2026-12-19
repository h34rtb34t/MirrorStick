# Console commands

Type `help` in the console for the live list. Press `B` on an empty line for the next theme.

| Command | What it does |
|---|---|
| `sync` | copy the source into the mirror; archive replaced and removed files |
| `sync -Dry` / `plan` | show what a sync would do, change nothing |
| `status` | the banner with the current state |
| `source` | the source folder, whether it answers, the recorded server (`source -Pin` records it) |
| `zips` | the archive, one zip per run, newest first |
| `ziplist N [text]` | what is inside zip N, optionally only paths containing text |
| `extract N text` | restore matching files from zip N into `_RESTORED` |
| `log [N]` | the last N lines of the latest run log |
| `space` | free space, size of the mirror and of the archive |
| `files` / `archive` | open the mirror folder / the archive folder |
| `theme [id]` / `b` | list or switch themes |
| `plugins` | list plugins; `plugins enable <id>`, `plugins disable <id>` |
| `setup` / `config` | the questions again / show or change a setting |
| `check` | health check: settings, source, 7-Zip, archive folder, interrupted sync, guard |
| `diag` | how the logo will be drawn in this terminal |
| `version` | version |
| `hide` / `unhide` | hide or show the archive and settings folders |
| `eject` | safely remove the disk |
| `machines`, `trust`, `untrust N`, `visitors`, `clearvisits`, `me` | the machine guard, see [GUARD.md](GUARD.md) |

## Sync options

`sync` accepts the engine's options directly: `-Dry`, `-Source <path>`, `-MinPct <n>`, `-Threads <n>`, `-Password <text>`, `-AnyDrive`, `-PinServer`, `-Help` (also `-h`, `--help`, `help`). Unknown options are refused, never treated as "run it anyway".

## Your own commands

Drop a `.ps1` file in `commands\` that defines a function; its name becomes a console command, and the synopsis shows in `help`.

```powershell
<#
.SYNOPSIS
Counts the files in the mirror.
#>
function mirror-count {
    $n = (Get-ChildItem -LiteralPath (Get-MSPaths).Mirror -Recurse -File | Measure-Object).Count
    Write-MSLine ('  ' + $n + ' file(s)') 'good'
}
```

`commands\mirror-count.ps1.sample` is exactly this; remove `.sample` to enable it. These files run in the console with your rights.
