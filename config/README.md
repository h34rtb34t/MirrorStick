# config

Your own settings live here, in `mirrorstick.json`. The first time you open `MirrorStick.cmd` it asks a few questions and writes the file.
Nothing in this folder except this file and `config.example.json` is part of the repository (see `.gitignore`), so your names,
paths, logo location and password never leave your PC.

Besides `mirrorstick.json` this folder holds, when you use the matching features:

| File | What |
|---|---|
| `source-server.txt` | the network server the source belongs to (when "pin server" is on) |
| `trusted.json` | the machines registered with the guard (hidden) |
| `visits.jsonl` | the visits the guard refused, if recording is on (hidden) |
| `cache\` | the logo converted for your console |

`config.example.json` shows every setting. To use another place for the settings set the environment variable `MIRRORSTICK_CONFIG` to a full file path.