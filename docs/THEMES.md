# Themes

A theme is a folder in `themes\` with a `theme.json`:

```json
{ "name": "My theme", "order": 70, "layout": "frame", "showLogo": true,
  "colors": { "accent": "#4cc3dd", "title": "#ffffff", "label": "#8a9aa5", "value": "#e8edef",
              "dim": "#5b666d", "good": "#5fe08a", "warn": "#f0c040", "bad": "#ff6b6b" } }
```

The folder name is the theme id. Pick one with `theme my-theme`; press `B` on an empty line to cycle through all of them in `order`.

## Layouts

| `layout` | look |
|---|---|
| `frame` | boxed header |
| `bar` | a coloured title bar |
| `rule` | thin rules above and below |
| `block` | big block letters for the name |
| `custom` | your own `banner.ps1` draws everything |

## Colours

Eight roles: `accent`, `title`, `label`, `value`, `dim`, `good`, `warn`, `bad`. A value is `#rrggbb`, `r,g,b`, or the name of another role. Roles you leave out fall back to the defaults.

## Custom banner

With `"layout": "custom"` add `banner.ps1` next to `theme.json`. It must define a function `Show-ThemeBanner -Ctx <context> -Theme <theme>`; MirrorStick calls it every time the banner is drawn. `themes\aurora\banner.ps1` is a complete example (a title whose letters fade between two colours).

```powershell
function Show-ThemeBanner {
    param($Ctx, $Theme)
    Out-MSAnsi ("   " + $Ctx.AppName + "  " + $Ctx.Right)
    Show-MSStatusRows $Ctx
    Show-MSCommandRows $Ctx
}
```

`$Ctx` carries `AppName`, `Company`, `Tagline`, `Version`, `Title`, `Right`, `Width`, `Status` (`Source`, `Mirror`, `LastRun`, `Archive` with matching `...Role` colour roles, and `Interrupted`) and `Commands`. Helpers: `Seg`, `Format-MSRow`, `Out-MSAnsi`, `Get-MSFg`, `Get-MSBg`, `Resolve-MSColor`, `Get-MSBlockRows`. Keep it quick: it runs on every `status`.

## Logo

The logo is drawn by the banner when `logo.enabled` is true and the theme has `"showLogo": true`. In Windows Terminal 1.22+ it is a sharp Sixel image; elsewhere it is built from colour half-blocks. A transparent PNG at least 400 px wide gives the best result. `logo.darkToLight` swaps near-black pixels for light grey so dark logos stay visible on a dark terminal. Run `diag` to see which method your terminal uses.
