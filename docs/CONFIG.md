# Configuration

Settings live in `config\mirrorstick.json` (created by the first-run wizard, ignored by git). Set `MIRRORSTICK_CONFIG` to use a different file. `config\config.example.json` shows every key.

Change a value in the console with `config <key> <value>`, for example `config safety.minPercent 70`. Run `config` alone to list everything (the password is shown as `********`). Numbers, true/false and lists (comma separated) are typed for you; a wrong type is refused.

| Key | Default | Meaning |
|---|---|---|
| `appName` | MirrorStick | name in the banner and window title |
| `companyName` | empty | optional second name next to it |
| `tagline` | one-way mirror... | grey text under the name |
| `source.path` | none | the folder to mirror (read only) |
| `source.requireNetworkDrive` | false | refuse a source that is not a network location |
| `source.pinServer` | false | remember which server the source belongs to and refuse another one (see below) |
| `storage.root` | empty | where the mirror and archive live; empty = next to the program |
| `storage.copyFolder` | Mirror | folder name of the mirror |
| `storage.archiveFolder` | _archive | folder name of the archive; must differ from the mirror |
| `archive.encrypt` | true | AES-256 encrypt the zips |
| `archive.passwordMode` | prompt | `prompt`, `env` (`MIRRORSTICK_PASSWORD`) or `config` |
| `archive.password` | empty | only used in `config` mode; stored in plain text, so protect the file |
| `archive.compression` | 1 | 7-Zip level 0 (store) to 9 |
| `archive.batchMB` | 3500 | split very large archives into several zips |
| `safety.minPercent` | 80 | stop when the source has less than this % of the mirror's file count |
| `sync.threads` | 8 | parallel copy threads |
| `logo.enabled` | false | draw a logo in the banner |
| `logo.file` | empty | a PNG (transparent background works best) |
| `logo.darkToLight` | false | turn near-black parts light grey for dark terminals |
| `theme` | frame | theme id |
| `guard.enabled`, `guard.recordVisits`, `guard.title`, `guard.message`, `guard.visitFields` | off | the machine guard, see [GUARD.md](GUARD.md). `guard.passphraseHash` and `guard.passphraseSalt` are written by setup and cannot be edited with `config` |
| `plugins.enabled` | [] | plugin ids that may run |
| `tools.sevenZip` | empty | explicit path to `7za.exe` |

## Environment variables

| Variable | Use |
|---|---|
| `MIRRORSTICK_CONFIG` | path of the config file |
| `MIRRORSTICK_PASSWORD` | archive password (`env` mode) |
| `MIRRORSTICK_7ZA` | path of `7za.exe` |
| `MIRRORSTICK_DEBUG` | print stack traces on errors |

## Server pinning

With `source.pinServer` on, the first real sync records the server name of the source. Later runs refuse a source that resolves to a different server, which stops a mistyped or hijacked path from emptying your mirror. `source -Pin` re-records it on purpose.

## Passwords

`prompt` is the safest (nothing stored). `env` suits scheduled tasks. `config` stores the password in the clear in your config file, which is convenient and weak: anyone who can read the file can open the archives. Choose it only for disks you physically control.
