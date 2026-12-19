# Contributing

Thanks for helping. Small, focused changes are easiest to review.

## Ground rules

- **Keep it generic.** No company names, logos, paths, accounts or machine names in code, docs, tests or screenshots. Use neutral placeholders such as `D:\Work\Projects`.
- **Both shells.** Everything must work in Windows PowerShell 5.1 and PowerShell 7. Remember 5.1 quirks: files with non-ASCII characters need a UTF-8 BOM (or keep scripts ASCII), `.Count` on a single object needs `@()`, and `Add-Type` C# must not use newer APIs.
- **Plugins stay opt-in.** Nothing may run unless its id is in `plugins.enabled`.
- **The source is read-only.** No change may write to the source folder.

## Run the tests

```
powershell -ExecutionPolicy Bypass -File tools\Install-7zip.ps1
pwsh -File tests\run-all.ps1
```

All suites must pass under both shells. Add a test for every behaviour you add or fix: `tests\test-sync.ps1` for the engine, `tests\test-features.ps1` for everything else.

## Privacy check

Before opening a pull request:

```
pwsh -File tools\leak-scan.ps1 -Path .
```

It looks for user profile paths, e-mail addresses, IP addresses, password assignments, shipped programs, and any words you list in a blocklist file (`-BlocklistFile my-words.txt`, one per line; keep that file out of the repository). With `-History` it also scans git history.

## Style

- One function, one job; names in `Verb-MSNoun` form for library functions.
- Output through `Write-MSLine` so themes apply.
- Comments explain *why*.

## Pull requests

Describe the behaviour change, mention the shells you tested, and keep unrelated reformatting out.
