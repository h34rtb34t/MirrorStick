# plugins

A plugin is a folder here with two files:

```
plugins\my-plugin\plugin.json
plugins\my-plugin\plugin.ps1
```

It only runs when you turn it on: `plugins enable my-plugin` in the console (or add its id to `plugins.enabled` in your config).
**A plugin runs with your rights. Read it before you enable it.** See `docs\PLUGINS.md` for the full guide, the events and the helpers.
The three plugins shipped here are examples and are off by default.