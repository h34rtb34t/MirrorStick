# layouts.ps1 - the four built-in banner layouts (frame, bar, rule, block) and Show-MSBanner.
# Custom themes can use these helpers too:  Seg, Format-MSRow, Format-MSBoxRow, Get-MSBlockRows, Out-MSAnsi.

$script:MSTest = $false
$script:MSBox = @{
    TL = [string][char]0x2554; TR = [string][char]0x2557; BL = [string][char]0x255A; BR = [string][char]0x255D
    H = [string][char]0x2550; V = [string][char]0x2551; Rule = [string][char]0x2500
    Dot = [string][char]0x00B7; Bullet = [string][char]0x25CF; Warn = [string][char]0x25B2
}

function Seg([string]$text, [string]$color) { return , @($text, $color) }      # one coloured piece of a row

function Format-MSBoxRow {
    param($Left = @(), $Right = @(), [int]$Inner, [string]$Edge = 'accent')
    $ll = 0; foreach ($s in $Left) { $ll += ([string]$s[0]).Length }
    $rl = 0; foreach ($s in $Right) { $rl += ([string]$s[0]).Length }
    $pad = [math]::Max(1, $Inner - 2 - $ll - $rl)
    $row = New-Object System.Collections.ArrayList
    [void]$row.Add((Seg ('  ' + $script:MSBox.V) $Edge)); [void]$row.Add((Seg ' ' 'dim'))
    foreach ($s in $Left) { [void]$row.Add($s) }
    [void]$row.Add((Seg (' ' * $pad) 'dim'))
    foreach ($s in $Right) { [void]$row.Add($s) }
    [void]$row.Add((Seg ' ' 'dim')); [void]$row.Add((Seg $script:MSBox.V $Edge))
    return (Format-MSRow @($row))
}

function Get-MSBannerContext {
    param($Status, [int]$Width)
    $cfg = Get-MSConfig
    $title = (([string]$cfg.appName).ToUpperInvariant().ToCharArray() -join ' ')
    $right = [string]$cfg.companyName; if (-not $right) { $right = 'v' + (Get-MSVersion) }
    return @{
        AppName = [string]$cfg.appName; Company = [string]$cfg.companyName; Tagline = [string]$cfg.tagline
        Version = (Get-MSVersion); Title = $title; Right = $right; Width = $Width; Status = $Status
        Commands = @(@('sync', 'copy the source folder into the mirror'), @('plan', 'show what a sync would do, change nothing'),
                     @('status', 'last run and archive summary'), @('help', 'every command'), @('b', 'next theme'))
    }
}

function Show-MSStatusRows($Ctx, [int]$labelWidth = 10) {
    $s = $Ctx.Status
    $items = @(@('Source', $s.Source, $s.SourceRole), @('Mirror', $s.Mirror, $s.MirrorRole), @('Last run', $s.LastRun, $s.LastRole), @('Archive', $s.Archive, $s.ArchiveRole))
    foreach ($i in $items) { Out-MSAnsi (Format-MSRow @((Seg ('   ' + $i[0].PadRight($labelWidth)) 'label'), (Seg ([string]$i[1]) $i[2]))) }
}
function Show-MSCommandRows($Ctx) {
    foreach ($c in $Ctx.Commands) { Out-MSAnsi (Format-MSRow @((Seg ('   ' + $c[0].PadRight(12)) 'accent'), (Seg $c[1] 'label'))) }
}

function Show-MSLayoutFrame($Ctx) {
    $in = $Ctx.Width - 2; $B = $script:MSBox
    Out-MSAnsi ''
    Out-MSAnsi (Format-MSRow @((Seg ('  ' + $B.TL + ($B.H * $in) + $B.TR) 'accent')))
    Out-MSAnsi (Format-MSBoxRow @((Seg $Ctx.Title 'title')) @((Seg $Ctx.Right 'accent')) $in)
    Out-MSAnsi (Format-MSBoxRow @((Seg $Ctx.Tagline 'label')) @() $in)
    Out-MSAnsi (Format-MSRow @((Seg ('  ' + $B.BL + ($B.H * $in) + $B.BR) 'accent')))
    Out-MSAnsi ''
    Show-MSStatusRows $Ctx
    Out-MSAnsi ''
    Show-MSCommandRows $Ctx
}

function Show-MSLayoutBar($Ctx) {
    $left = '  ' + $Ctx.Title; $right = $Ctx.Right + '  '
    $pad = [math]::Max(1, $Ctx.Width + 2 - $left.Length - $right.Length)
    Out-MSAnsi ''
    Out-MSAnsi ((Get-MSBg 'accent') + (Get-MSFg 'ink') + $left + (' ' * $pad) + $right + $script:MSReset)
    Out-MSAnsi (Format-MSRow @((Seg ('  ' + $Ctx.Tagline) 'label')))
    Out-MSAnsi ''
    $s = $Ctx.Status
    Out-MSAnsi (Format-MSRow @((Seg '  Source   ' 'label'), (Seg ([string]$s.Source) $s.SourceRole)))
    Out-MSAnsi (Format-MSRow @((Seg '  Mirror   ' 'label'), (Seg ([string]$s.Mirror) $s.MirrorRole)))
    Out-MSAnsi (Format-MSRow @((Seg '  Archive  ' 'label'), (Seg ([string]$s.Archive) $s.ArchiveRole), (Seg '     Last run  ' 'label'), (Seg ([string]$s.LastRun) $s.LastRole)))
    Out-MSAnsi ''
    $row = New-Object System.Collections.ArrayList; [void]$row.Add((Seg '  ' 'dim'))
    foreach ($c in $Ctx.Commands) { [void]$row.Add((Seg $c[0] 'accent')); [void]$row.Add((Seg ('  ' + $c[1].Split(',')[0].Split(' ')[0] + '   ') 'label')) }
    Out-MSAnsi (Format-MSRow @($row))
}

function Show-MSLayoutRule($Ctx) {
    $rule = '  ' + ($script:MSBox.Rule * $Ctx.Width); $s = $Ctx.Status
    Out-MSAnsi ''
    Out-MSAnsi (Format-MSRow @((Seg $rule 'accent')))
    Out-MSAnsi (Format-MSRow @((Seg ('   ' + $Ctx.AppName + ' ') 'accent'), (Seg $Ctx.Right 'title'), (Seg ('   ' + $script:MSBox.Dot + '   ' + $Ctx.Tagline) 'label')))
    Out-MSAnsi (Format-MSRow @((Seg $rule 'accent')))
    Out-MSAnsi (Format-MSRow @((Seg '   [ SOURCE ]    ' 'accent'), (Seg ([string]$s.Source) $s.SourceRole)))
    Out-MSAnsi (Format-MSRow @((Seg '   [ MIRROR ]    ' 'accent'), (Seg ([string]$s.Mirror) $s.MirrorRole)))
    Out-MSAnsi (Format-MSRow @((Seg '   [ LAST RUN ]  ' 'accent'), (Seg ([string]$s.LastRun) $s.LastRole)))
    Out-MSAnsi (Format-MSRow @((Seg '   [ ARCHIVE ]   ' 'accent'), (Seg ([string]$s.Archive) $s.ArchiveRole)))
    Out-MSAnsi (Format-MSRow @((Seg $rule 'accent')))
    $row = New-Object System.Collections.ArrayList; [void]$row.Add((Seg '   > ' 'accent'))
    $first = $true
    foreach ($c in $Ctx.Commands) { if (-not $first) { [void]$row.Add((Seg ('  ' + $script:MSBox.Dot + '  ') 'dim')) }; $first = $false; [void]$row.Add((Seg $c[0] 'title')) }
    Out-MSAnsi (Format-MSRow @($row))
}

function Show-MSLayoutBlock($Ctx) {
    $name = $Ctx.AppName.Split(' ')[0]; if ($name.Length -gt 8) { $name = $name.Substring(0, 8) }
    $rows = Get-MSBlockRows $name 1
    $side = @(@($Ctx.Right, 'title'), @($Ctx.Tagline, 'label'), @(('v' + $Ctx.Version), 'dim'), @('', 'dim'), @('', 'dim'))
    Out-MSAnsi ''
    for ($i = 0; $i -lt 5; $i++) { Out-MSAnsi (Format-MSRow @((Seg ('   ' + $rows[$i]) 'accent'), (Seg ('     ' + $side[$i][0]) $side[$i][1]))) }
    Out-MSAnsi ''
    Show-MSStatusRows $Ctx
    Out-MSAnsi ''
    Show-MSCommandRows $Ctx
}

function Show-MSBanner {
    param([switch]$NoClear)
    $theme = Get-MSCurrentTheme
    $cfg = Get-MSConfig
    $st = Get-MSStatus
    if (-not ($NoClear -or $script:MSTest)) { Clear-Host }
    if ($theme.ShowLogo) { [void](Show-MSLogo) }
    $w = 100; try { $w = [math]::Min(100, [Console]::WindowWidth - 4) } catch { }
    if ($w -lt 60) { $w = 60 }
    $ctx = Get-MSBannerContext -Status $st -Width $w
    $layout = [string]$theme.Layout
    if ($layout -eq 'custom' -and $theme.HasBanner) {
        . (Join-Path $theme.Path 'banner.ps1')
        Show-ThemeBanner -Ctx $ctx -Theme $theme
    } else {
        switch ($layout) { 'bar' { Show-MSLayoutBar $ctx } 'rule' { Show-MSLayoutRule $ctx } 'block' { Show-MSLayoutBlock $ctx } default { Show-MSLayoutFrame $ctx } }
    }
    if ($st.Interrupted) { Out-MSAnsi (Format-MSRow @((Seg ('   ' + $script:MSBox.Warn + ' The previous sync was interrupted (stick pulled out or window closed). Run  sync  again: it cleans up and re-checks everything.') 'warn'))) }
    $all = @(Get-MSThemes)
    Out-MSAnsi (Format-MSRow @((Seg ('   theme ' + ($script:MSThemeIndex + 1) + ' of ' + $all.Count + ': ' + $theme.Name + '   ' + $script:MSBox.Dot + '   press B for the next one') 'dim')))
    Out-MSAnsi ''
}