# commands

Every `*.ps1` file in this folder is loaded when the console starts. Put your own PowerShell functions in it and they become console
commands, listed under "your commands" in `help` with their synopsis. No manifest, no registration.

```powershell
<#
.SYNOPSIS
Counts the files in the mirror.
#>
function mirror-count {
    (Get-ChildItem -LiteralPath (Get-MSPaths).Mirror -Recurse -File).Count
}
```

Helpers you can call: `Get-MSPaths`, `Get-MSConfig`, `Write-MSLine <text> <colour>`, `Format-MSRow`, `Seg`. Files that end in `.sample` are ignored.