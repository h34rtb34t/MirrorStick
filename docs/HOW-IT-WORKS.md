# How it works

## One run, in order

1. **Checks.** Guard (if on), password available, 7-Zip found, source answers, server matches the pinned one.
2. **Scan.** The source and the mirror are listed in parallel with a long-path-safe reader (paths over 260 characters work in Windows PowerShell 5.1 too).
3. **Plan.** Each file is compared by size and modification time (2 s tolerance, plus 1 h for daylight-saving shifts):
   - only in the source: **new**
   - in both and different: **changed**
   - only in the mirror: **removed**
   - a removed and a new file with the same name, size and time, or the same size and time: **moved/renamed** (nothing is copied or archived, the mirror file is renamed)
4. **Safety stops.** Stop, without changing anything, when the source is empty, unreachable, or has less than `safety.minPercent` of the mirror's file count, or when the target lacks space.
5. **Copy.** New and changed files are copied into the mirror under temporary names (`~xxxxxx`) by `sync.threads` workers.
6. **Archive.** The mirror's old versions and removed files are added to a zip, with `_ARCHIVED_FILES.txt` listing what is inside. AES-256 when encryption is on. Very large sets are split by `archive.batchMB`.
7. **Apply.** Only now temporary files are renamed into place, removed files are deleted from the mirror, moves are done and empty folders are removed.
8. **Record.** `last-run.txt`, a log and the file list are written; plugins get `SyncDone`.

## Why this order

Nothing in the mirror is replaced or deleted before its old version is safely inside a zip. If power fails during copy or archive, the mirror still holds the old state plus temporary files, which the next run recognises (`run-in-progress.txt`) and removes.

## Not covered

- The source is never modified, so deleting a file in the source is the only way to "lose" it, and even then the mirror's last copy goes into the archive.
- Files open exclusively by another program cannot be read; they are listed and retried next run.
- It mirrors file contents, times and names, not permissions or alternate data streams.

## Files it writes

In the storage folder: `Mirror\` (the copy), `_archive\` (zips, `log\`, `last-run.txt`). In the program folder: `config\` (settings, cache, hidden guard files).
