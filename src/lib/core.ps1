# core.ps1 - paths, configuration, colours and small helpers shared by every MirrorStick script.
# Dot-source it:   . (Join-Path $PSScriptRoot 'lib\core.ps1')

$script:MSRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)      # <MirrorStick folder>
$script:MSVersion = '0.0.0'
try { $script:MSVersion = ([IO.File]::ReadAllText((Join-Path $script:MSRoot 'VERSION'))).Trim() } catch { }
$script:MSConfig = $null
$script:ESC = [char]27
$script:MSBS = [string][char]92              # a backslash

function Get-MSRoot { return $script:MSRoot }
function Get-MSVersion { return $script:MSVersion }
function Get-MSConfigPath {
    if ($env:MIRRORSTICK_CONFIG) { return $env:MIRRORSTICK_CONFIG }
    return (Join-Path (Join-Path $script:MSRoot 'config') 'mirrorstick.json')
}
function Get-MSDataDir {                       # where the guard lists, the source-server record and caches live
    $d = Split-Path -Parent (Get-MSConfigPath)
    if (-not (Test-Path -LiteralPath $d)) { [void][IO.Directory]::CreateDirectory($d) }
    return $d
}

function Get-MSDefaultConfig {
    return [ordered]@{
        version     = 1
        appName     = 'MirrorStick'
        companyName = ''
        tagline     = 'one-way mirror with a safety archive'
        source      = [ordered]@{ path = ''; requireNetworkDrive = $false; pinServer = $false }
        storage     = [ordered]@{ root = ''; copyFolder = 'Mirror'; archiveFolder = '_archive' }
        archive     = [ordered]@{ encrypt = $true; passwordMode = 'prompt'; password = ''; compression = 1; batchMB = 3500 }
        safety      = [ordered]@{ minPercent = 80 }
        sync        = [ordered]@{ threads = 8 }
        logo        = [ordered]@{ enabled = $false; file = ''; darkToLight = $false }
        theme       = 'frame'
        guard       = [ordered]@{ enabled = $false; recordVisits = $false; passphraseHash = ''; passphraseSalt = ''; title = 'STOP'; message = 'This machine is not registered.'; visitFields = @('time', 'computer', 'user', 'reason') }
        plugins     = [ordered]@{ enabled = @() }
        tools       = [ordered]@{ sevenZip = '' }
    }
}

function ConvertTo-MSHashtable($o) {
    if ($null -eq $o) { return $null }
    if ($o -is [System.Collections.IDictionary]) {
        $h = [ordered]@{}; foreach ($k in $o.Keys) { $h[$k] = ConvertTo-MSHashtable $o[$k] }; return $h
    }
    if ($o -is [PSCustomObject]) {
        $h = [ordered]@{}; foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = ConvertTo-MSHashtable $p.Value }; return $h
    }
    if ($o -is [System.Collections.IEnumerable] -and -not ($o -is [string])) {
        $list = @(); foreach ($i in $o) { $list += , (ConvertTo-MSHashtable $i) }; return , $list
    }
    return $o
}

function Merge-MSConfig($base, $over) {         # $over wins; unknown keys are kept; arrays are replaced
    foreach ($k in @($over.Keys)) {
        if (($base.Contains($k)) -and ($base[$k] -is [System.Collections.IDictionary]) -and ($over[$k] -is [System.Collections.IDictionary])) {
            $base[$k] = Merge-MSConfig $base[$k] $over[$k]
        } else { $base[$k] = $over[$k] }
    }
    return $base
}

function Test-MSConfigExists { return (Test-Path -LiteralPath (Get-MSConfigPath)) }

function Get-MSConfig {
    param([switch]$Reload)
    if ($script:MSConfig -and -not $Reload) { return $script:MSConfig }
    $cfg = Get-MSDefaultConfig
    $p = Get-MSConfigPath
    if (Test-Path -LiteralPath $p) {
        try {
            $text = [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)
            $json = ConvertFrom-Json -InputObject $text
            $cfg = Merge-MSConfig $cfg (ConvertTo-MSHashtable $json)
        } catch { throw ('The configuration file is not valid JSON: ' + $p + '   (' + $_.Exception.Message + ')') }
    }
    $cfg.plugins.enabled = @($cfg.plugins.enabled | Where-Object { $_ })
    $cfg.guard.visitFields = @($cfg.guard.visitFields | Where-Object { $_ })
    $script:MSConfig = $cfg
    return $cfg
}

function Save-MSConfig($cfg) {
    $p = Get-MSConfigPath
    $d = Split-Path -Parent $p
    if (-not (Test-Path -LiteralPath $d)) { [void][IO.Directory]::CreateDirectory($d) }
    [IO.File]::WriteAllText($p, (ConvertTo-Json -InputObject $cfg -Depth 8), (New-Object Text.UTF8Encoding($false)))
    $script:MSConfig = $null
}

# where the copy and the archive live
function Get-MSPaths {
    param($Config)
    if (-not $Config) { $Config = Get-MSConfig }
    $root = [string]$Config.storage.root
    if (-not $root) { $root = Split-Path -Parent $script:MSRoot }
    $root = $root.TrimEnd($script:MSBS[0])
    return @{
        Root    = $root
        Mirror  = (Join-Path $root $Config.storage.copyFolder)
        Archive = (Join-Path $root $Config.storage.archiveFolder)
        Source  = ([string]$Config.source.path).TrimEnd($script:MSBS[0])
    }
}

# ------------------------------------------------------------------ colours
$script:MSPalette = @{
    white = @(242, 242, 242); gray = @(150, 150, 150); dim = @(100, 100, 100); ink = @(12, 12, 12)
    green = @(60, 200, 90); red = @(235, 70, 70); yellow = @(240, 200, 60); orange = @(240, 150, 50)
    cyan = @(58, 200, 220); blue = @(90, 150, 240); teal = @(0, 168, 150); pink = @(240, 120, 170); purple = @(150, 110, 230)
}
$script:MSRoles = @{ accent = 'orange'; title = 'white'; label = 'gray'; value = 'white'; dim = 'dim'; good = 'green'; warn = 'yellow'; bad = 'red' }   # role -> colour; the active theme replaces these

function Resolve-MSColor([string]$c) {                  # role, name, #rrggbb, #rgb or "r,g,b"  ->  @(r,g,b)
    if (-not $c) { return $script:MSPalette.white }
    if ($script:MSRoles.ContainsKey($c)) { $c = $script:MSRoles[$c] }
    if ($script:MSPalette.ContainsKey($c)) { return $script:MSPalette[$c] }
    if ($c -match '^#?([0-9a-fA-F]{6})$') { $h = $Matches[1]; return @([Convert]::ToInt32($h.Substring(0, 2), 16), [Convert]::ToInt32($h.Substring(2, 2), 16), [Convert]::ToInt32($h.Substring(4, 2), 16)) }
    if ($c -match '^#?([0-9a-fA-F]{3})$') { $h = $Matches[1]; return @(([Convert]::ToInt32($h.Substring(0, 1), 16) * 17), ([Convert]::ToInt32($h.Substring(1, 1), 16) * 17), ([Convert]::ToInt32($h.Substring(2, 1), 16) * 17)) }
    if ($c -match '^(\d{1,3}),(\d{1,3}),(\d{1,3})$') { return @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3]) }
    return $script:MSPalette.white
}
function Get-MSFg([string]$c) { $r = Resolve-MSColor $c; return ($script:ESC + '[38;2;' + $r[0] + ';' + $r[1] + ';' + $r[2] + 'm') }
function Get-MSBg([string]$c) { $r = Resolve-MSColor $c; return ($script:ESC + '[48;2;' + $r[0] + ';' + $r[1] + ';' + $r[2] + 'm') }
$script:MSReset = $script:ESC + '[0m'

# a row is an array of @(text, colour) pairs; a single pair is accepted too
function Format-MSRow($row) {
    if (@($row).Count -eq 2 -and $row[0] -is [string] -and $row[1] -is [string]) { $row = , @($row[0], $row[1]) }
    $s = ''
    foreach ($p in $row) { $s += (Get-MSFg $p[1]) + $p[0] }
    return $s + $script:MSReset
}
function Out-MSAnsi([string]$s) { [Console]::Out.Write($s + "`n") }
function Write-MSLine {                                  # a plain coloured line, usable from plugins
    param([string]$Text = '', [string]$Color = 'white')
    Out-MSAnsi (Format-MSRow @(, @($Text, $Color)))
}

function Enable-MSVt {                                   # 24-bit colour codes in the classic Windows console
    try {
        if (-not ('MirrorStick.Con' -as [type])) {
            Add-Type -Namespace MirrorStick -Name Con -MemberDefinition '[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern System.IntPtr GetStdHandle(int h); [System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool GetConsoleMode(System.IntPtr h, out uint m); [System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool SetConsoleMode(System.IntPtr h, uint m);' -ErrorAction Stop
        }
        $h = [MirrorStick.Con]::GetStdHandle(-11); $m = [uint32]0
        if ([MirrorStick.Con]::GetConsoleMode($h, [ref]$m)) { [void][MirrorStick.Con]::SetConsoleMode($h, ($m -bor 4)) }
    } catch { }
}

function Write-MSHiddenText([string]$p, [string]$text, [bool]$append) {     # files the user should not trip over
    try { if ([IO.File]::Exists($p)) { [IO.File]::SetAttributes($p, [IO.FileAttributes]::Normal) } } catch { }
    $enc = New-Object System.Text.UTF8Encoding($false)
    if ($append) { [IO.File]::AppendAllText($p, $text, $enc) } else { [IO.File]::WriteAllText($p, $text, $enc) }
    try { [IO.File]::SetAttributes($p, [IO.FileAttributes]::Hidden) } catch { }
}

function Get-MSServerId([string]$path) {               # the server behind a mapped drive or a UNC path, for example \\HOST\share
    try {
        $two = $script:MSBS + $script:MSBS
        if ($path.StartsWith($two)) {
            $parts = $path.TrimStart($script:MSBS[0]).Split($script:MSBS[0])
            if ($parts.Count -ge 2) { return ($two + $parts[0] + $script:MSBS + $parts[1]) }
        }
        $d = Get-CimInstance -ClassName Win32_LogicalDisk -Filter ("DeviceID='" + $path.Substring(0, 2) + "'") -ErrorAction Stop
        if ($d.ProviderName) { return [string]$d.ProviderName }
    } catch { }
    return $null
}