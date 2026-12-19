# Machine guard (optional)

The guard lets MirrorStick run only on computers you registered. It is **off by default**. Turn it on in `setup` or with `config guard.enabled true`.

## What it does

- A computer is identified by a SHA-256 of its Windows machine GUID plus its name.
- `trust` registers the computer you are on; `untrust N` removes one; `machines` lists them.
- On an unregistered computer the console and the sync stop with a large STOP screen (title and message are yours: `guard.title`, `guard.message`) and run nothing.
- If `guard.recordVisits` is on, each refused attempt is written to a hidden file. `time` and `reason` are always written; you choose the rest with `guard.visitFields`. Available: `computer`, `user`, `domain`, `psVersion`, `os`, `maker`, `model`, `ramGB`, `biosSerial`, `ip`, `mac`, `gateway`, `mappedDrives`, `drive`, `startedBy`. The default is `computer` and `user`. Nothing is recorded unless you turn recording on, and nothing is ever sent anywhere.
- Registering a computer (`trust`), removing one (`untrust`) and deleting the visit record (`clearvisits`) need the passphrase you set in setup (stored only as a salted hash). A wrong passphrase on `trust` counts as a refused visit.

## What it is not

> **The guard is a speed bump, not security.** Anyone who can read the disk can copy the files, edit the list of trusted machines, or run the sync script directly. It deters casual use on the wrong PC and leaves a note of who tried; it does not protect data.

For real protection encrypt the disk (BitLocker To Go) and use the encrypted archives.

## Privacy note

The visit record can contain a computer name and a user name of **other people's** machines. Where you are required to inform people about such data, keep `recordVisits` off, or record only `time` and `reason` (set `guard.visitFields` to an empty list). `visitors` shows the record; `clearvisits` deletes it.
