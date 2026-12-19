# sevenzip.ps1 - finds 7-Zip and resolves the archive password.
# 7-Zip writes the AES-256 encrypted zips. Setup can download it (tools\Install-7zip.ps1), or it is found on the PC.

function Get-MSSevenZip {
    $cfg = Get-MSConfig
    $cands = @()
    if ($cfg.tools.sevenZip) { $cands += [string]$cfg.tools.sevenZip }
    if ($env:MIRRORSTICK_7ZA) { $cands += $env:MIRRORSTICK_7ZA }
    $cands += (Join-Path (Join-Path (Get-MSRoot) 'tools') '7za.exe')
    foreach ($n in '7za.exe', '7z.exe') { $c = Get-Command $n -ErrorAction SilentlyContinue; if ($c) { $cands += $c.Source } }
    foreach ($pf in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) { if ($pf) { $cands += (Join-Path $pf '7-Zip\7z.exe') } }
    foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath $c)) { return $c } }
    return $null
}

function Get-MSArchivePassword {
    param([string]$Given = '')
    $cfg = Get-MSConfig
    if (-not $cfg.archive.encrypt) { return $null }
    if ($Given) { return $Given }
    if ($env:MIRRORSTICK_PASSWORD) { return $env:MIRRORSTICK_PASSWORD }
    if ($cfg.archive.passwordMode -eq 'config' -and $cfg.archive.password) { return [string]$cfg.archive.password }
    if ([Console]::IsInputRedirected) { return $null }
    $sec = Read-Host 'Archive password' -AsSecureString
    return [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
}