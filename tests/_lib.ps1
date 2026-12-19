# _lib.ps1 - small helpers shared by the test scripts (no test framework needed).
$script:ok = 0; $script:bad = 0; $script:LastOut = ''; $script:LastExit = 0
$script:Repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $script:Repo 'src\lib\core.ps1')          # Get-MSConfig, Save-MSConfig ... for the helpers below

function Assert-That([bool]$c, [string]$msg) {
    if ($c) { $script:ok++; Write-Host ('  PASS  ' + $msg) -ForegroundColor Green }
    else {
        $script:bad++; Write-Host ('  FAIL  ' + $msg + '   [exit ' + $script:LastExit + ']') -ForegroundColor Red
        if ($script:LastOut) { Write-Host (($script:LastOut.Trim() -replace '(?m)^', '        | ')) -ForegroundColor DarkGray }
    }
}
function Write-Section([string]$t) { Write-Host ("`n" + $t) -ForegroundColor White }
function Write-Result {
    Write-Host ''
    $col = 'Red'; if ($script:bad -eq 0) { $col = 'Green' }
    Write-Host ('RESULT: ' + $script:ok + ' passed, ' + $script:bad + ' failed') -ForegroundColor $col
}

function Find-SevenZip {
    $c = @()
    if ($env:MIRRORSTICK_7ZA) { $c += $env:MIRRORSTICK_7ZA }
    $c += (Join-Path $script:Repo 'tools\7za.exe')
    foreach ($n in '7za.exe', '7z.exe') { $g = Get-Command $n -ErrorAction SilentlyContinue; if ($g) { $c += $g.Source } }
    foreach ($pf in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) { if ($pf) { $c += (Join-Path $pf '7-Zip\7z.exe') } }
    foreach ($x in $c) { if ($x -and (Test-Path -LiteralPath $x)) { return $x } }
    return $null
}

# a fresh work folder with a config pointing at fake source / storage folders; returns paths
function New-Fake {
    param([string]$Work, [hashtable]$Config = @{})
    if (Test-Path -LiteralPath $Work) { Remove-Item -LiteralPath $Work -Recurse -Force }
    $f = @{ Work = $Work; Src = (Join-Path $Work 'source'); Store = (Join-Path $Work 'stick'); Cfg = (Join-Path $Work 'cfg\mirrorstick.json') }
    foreach ($d in $f.Src, $f.Store, (Split-Path -Parent $f.Cfg)) { [void][IO.Directory]::CreateDirectory($d) }
    $env:MIRRORSTICK_CONFIG = $f.Cfg
    $env:MIRRORSTICK_PASSWORD = 'unit-test-pass'
    $sz = Find-SevenZip; if ($sz) { $env:MIRRORSTICK_7ZA = $sz }
    $env:MIRRORSTICK_FAKE_MACHINE = $null
    $cfg = Get-MSDefaultConfig
    $cfg.source.path = $f.Src; $cfg.storage.root = $f.Store; $cfg.archive.passwordMode = 'env'
    foreach ($k in $Config.Keys) {
        $parts = $k.Split('.'); $node = $cfg
        for ($i = 0; $i -lt $parts.Count - 1; $i++) { $node = $node[$parts[$i]] }
        $node[$parts[-1]] = $Config[$k]
    }
    Save-MSConfig $cfg
    return $f
}

function Set-FakeConfig([hashtable]$Fake, [hashtable]$Changes) {
    $env:MIRRORSTICK_CONFIG = $Fake.Cfg
    $cfg = Get-MSConfig -Reload
    foreach ($k in $Changes.Keys) {
        $parts = $k.Split('.'); $node = $cfg
        for ($i = 0; $i -lt $parts.Count - 1; $i++) { $node = $node[$parts[$i]] }
        $node[$parts[-1]] = $Changes[$k]
    }
    Save-MSConfig $cfg
}

function Invoke-Sync {
    param([string]$Shell = 'pwsh', [string[]]$Arguments = @())
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $script:Repo 'src\sync.ps1')) + $Arguments
    $script:LastOut = (& $Shell @a 2>&1 | Out-String)
    $script:LastExit = $LASTEXITCODE
    return $script:LastOut
}

function Get-Tree([string]$root) {
    if (-not (Test-Path -LiteralPath $root)) { return @() }
    $r = (Resolve-Path -LiteralPath $root).Path
    $lines = foreach ($f in Get-ChildItem -LiteralPath $r -Recurse -File -Force) { $f.FullName.Substring($r.Length).ToLower() + '|' + $f.Length + '|' + (Get-FileHash -LiteralPath $f.FullName).Hash }
    $dl = foreach ($d in Get-ChildItem -LiteralPath $r -Recurse -Directory -Force) { 'DIR|' + $d.FullName.Substring($r.Length).ToLower() }
    return @(@($lines) + @($dl) | Sort-Object)
}
function Test-SameTree($a, $b) { return ((@($a) -join "`n") -eq (@($b) -join "`n")) }

function New-TestFile([string]$root, [string]$rel, [int]$kb, [string]$when = '2026-12-01 10:00:00') {
    $p = Join-Path $root $rel
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $p))
    $b = New-Object byte[] ($kb * 1024); (New-Object Random ([Math]::Abs($rel.GetHashCode()))).NextBytes($b)
    [IO.File]::WriteAllBytes($p, $b)
    (Get-Item -LiteralPath $p).LastWriteTime = [datetime]$when
}
