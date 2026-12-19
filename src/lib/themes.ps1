# themes.ps1 - themes live in themes\<id>\theme.json. A theme picks a built-in layout (frame, bar, rule, block)
# and colours for the roles accent, title, label, value, dim, good, warn, bad. A theme folder can also hold a
# banner.ps1 that defines  Show-ThemeBanner  to draw a completely custom banner (layout "custom").

$script:MSTheme = $null
$script:MSThemeIndex = 0

function Get-MSThemesDir { return (Join-Path (Get-MSRoot) 'themes') }

function Get-MSThemes {
    $list = @()
    $dir = Get-MSThemesDir
    if (-not (Test-Path -LiteralPath $dir)) { return $list }
    foreach ($d in (Get-ChildItem -LiteralPath $dir -Directory)) {
        $f = Join-Path $d.FullName 'theme.json'
        if (-not (Test-Path -LiteralPath $f)) { continue }
        try { $j = ConvertTo-MSHashtable ([IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json) } catch { continue }
        $order = 100; if ($j.Contains('order')) { try { $order = [int]$j.order } catch { } }
        $layout = 'frame'; if ($j.Contains('layout')) { $layout = [string]$j.layout }
        $colors = @{}; if ($j.Contains('colors') -and ($j.colors -is [System.Collections.IDictionary])) { foreach ($k in $j.colors.Keys) { $colors[$k] = [string]$j.colors[$k] } }
        $showLogo = $true; if ($j.Contains('showLogo')) { $showLogo = [bool]$j.showLogo }
        $title = $d.Name; if ($j.Contains('name') -and $j.name) { $title = [string]$j.name }
        $list += [pscustomobject]@{ Id = $d.Name; Name = $title; Layout = $layout; Colors = $colors; ShowLogo = $showLogo; Order = $order; Path = $d.FullName; HasBanner = (Test-Path -LiteralPath (Join-Path $d.FullName 'banner.ps1')) }
    }
    return @($list | Sort-Object Order, Id)
}

function Use-MSTheme([string]$id) {
    $all = @(Get-MSThemes)
    $t = $all | Where-Object { $_.Id -eq $id } | Select-Object -First 1
    if (-not $t) { $t = $all | Select-Object -First 1 }
    if (-not $t) { $t = [pscustomobject]@{ Id = 'builtin'; Name = 'builtin'; Layout = 'frame'; Colors = @{}; ShowLogo = $true; Order = 0; Path = ''; HasBanner = $false } }
    $roles = @{ accent = 'orange'; title = 'white'; label = 'gray'; value = 'white'; dim = 'dim'; good = 'green'; warn = 'yellow'; bad = 'red' }
    foreach ($k in $t.Colors.Keys) { $roles[$k] = $t.Colors[$k] }
    $script:MSRoles = $roles
    $script:MSTheme = $t
    $idx = 0; for ($i = 0; $i -lt $all.Count; $i++) { if ($all[$i].Id -eq $t.Id) { $idx = $i } }
    $script:MSThemeIndex = $idx
    return $t
}

function Get-MSCurrentTheme { if (-not $script:MSTheme) { [void](Use-MSTheme (Get-MSConfig).theme) }; return $script:MSTheme }

function Switch-MSNextTheme {
    $all = @(Get-MSThemes)
    if ($all.Count -eq 0) { return (Get-MSCurrentTheme) }
    $next = ($script:MSThemeIndex + 1) % $all.Count
    return (Use-MSTheme $all[$next].Id)
}