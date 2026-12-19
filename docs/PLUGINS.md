# Plugins

A plugin adds behaviour without touching the program. It is a folder in `plugins\`:

```
plugins\my-plugin\plugin.json
plugins\my-plugin\plugin.ps1
```

`plugin.json`

```json
{ "id": "my-plugin", "name": "My plugin", "version": "1.0.0", "minVersion": "0.1.0",
  "description": "What it does in one line" }
```

`id` must equal the folder name. Plugins are **off by default**; turn one on with `plugins enable my-plugin` (or add the id to `plugins.enabled`). It loads the next time the console or a sync starts.

> A plugin is PowerShell code that runs with your rights. Read a plugin before enabling it, and only take plugins from people you trust.

## What a plugin can do

### React to events

```powershell
Register-MSHook -Event SyncDone -Script {
    param($e)
    [Console]::Beep(880, 200)
}
```

| Event | When | `$e` carries |
|---|---|---|
| `ConsoleStart` | console opened | nothing |
| `SyncStart` | a sync begins | `Source`, `Mirror`, `Archive`, `Dry` |
| `PlanReady` | the plan is computed | `New`, `Changed`, `Removed`, `Moved` (lists), `Unchanged` (count), `Dry` |
| `BeforeApply` | just before anything is written | `New`, `Changed`, `Removed`, `Moved` (counts) |
| `SyncDone` | finished | `Summary`, `ExitCode`, and when files were handled `New`, `Changed`, `Removed`, `Moved`, `Archived`, `Errors` |
| `SyncFailed` | stopped or failed | `Reason` |
| `GuardRefused` | the machine guard said no | `Reason` |

Commands registered by a plugin exist only in the console; in a sync run `Register-MSCommand` does nothing. Hooks run in order. A hook that throws is reported and skipped; the others still run and the sync is not affected.

### Add console commands

```powershell
Register-MSCommand -Name hello -Description 'say hello' -Script { param($who = 'world') Write-MSLine ('  Hello, ' + $who) 'good' }
```

The command appears in `help` under "from plugins".

## Helpers you can use

`$MirrorStick` (global, read it, do not rely on changing it) exposes `Version`, `Root`, `Context` (`console` or `sync`), `AppName` and `Paths` (`Root`, `Mirror`, `Archive`). `Get-MSConfig` returns the settings. Output helpers: `Write-MSLine <text> <role>` where role is `accent`, `label`, `value`, `dim`, `good`, `warn` or `bad`, and `Out-MSAnsi`. Prefer these so your output follows the active theme.

## Examples shipped

- `hello-world`: the smallest useful plugin (one command).
- `beep-when-done`: beeps after a sync.
- `sync-report`: writes a Markdown report of every sync into the archive folder.

Copy one, rename the folder and the `id`, and edit.

## Sharing

Publish the folder. Users drop it into `plugins\` and run `plugins enable <id>`. Please state what the plugin reads, writes and sends.
