# A custom banner. MirrorStick calls Show-ThemeBanner -Ctx <context> -Theme <theme> when the theme layout is "custom".
#   $Ctx.AppName  $Ctx.Company  $Ctx.Tagline  $Ctx.Version  $Ctx.Title  $Ctx.Right  $Ctx.Width
#   $Ctx.Status   (Source, SourceRole, Mirror, MirrorRole, LastRun, LastRole, Archive, ArchiveRole, Interrupted)
#   $Ctx.Commands (array of @(name, description))
# Helpers: Seg, Format-MSRow, Out-MSAnsi, Get-MSBlockRows, Get-MSFg, Get-MSBg, Resolve-MSColor. Colours can be names,
# #rrggbb values or roles (accent, title, label, value, dim, good, warn, bad).

function Show-ThemeBanner {
    param($Ctx, $Theme)
    # a title whose letters fade from one colour to another
    $from = Resolve-MSColor '#4cc3dd'; $to = Resolve-MSColor '#8f7bff'
    $text = $Ctx.AppName; $n = [math]::Max(1, $text.Length - 1); $line = '   '
    for ($i = 0; $i -lt $text.Length; $i++) {
        $t = $i / $n
        $r = [int]($from[0] + ($to[0] - $from[0]) * $t); $g = [int]($from[1] + ($to[1] - $from[1]) * $t); $b = [int]($from[2] + ($to[2] - $from[2]) * $t)
        $line += ([string][char]27 + '[1;38;2;' + $r + ';' + $g + ';' + $b + 'm' + $text[$i])
    }
    Out-MSAnsi ''
    Out-MSAnsi ($line + $script:MSReset + '   ' + (Get-MSFg 'label') + $Ctx.Right + $script:MSReset)
    Out-MSAnsi (Format-MSRow @((Seg ('   ' + $Ctx.Tagline) 'dim')))
    Out-MSAnsi ''
    Show-MSStatusRows $Ctx
    Out-MSAnsi ''
    Show-MSCommandRows $Ctx
}