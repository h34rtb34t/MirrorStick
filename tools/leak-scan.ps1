<#
  leak-scan.ps1 - looks for personal data before you publish.

  It scans a folder (every file, text and binary) and, with -History, the whole git history including commit
  authors and messages, for
    * the words in YOUR blocklist file (your name, company, user name, server names, drive paths ... one per line, case-insensitive)
    * Windows user paths such as C:\Users\<name>\ , e-mail addresses (except noreply and example ones), IPv4 and MAC addresses
    * access tokens, private keys, and password assignments that are not placeholders

  Keep your blocklist OUTSIDE the repository: the file itself would otherwise contain the words you want to hide.

  Usage:   pwsh tools\leak-scan.ps1 -Path . -BlocklistFile C:\private\blocklist.txt -History
  Exit code 0 = clean, 1 = findings, 2 = bad usage.
#>
[CmdletBinding()]
param(
    [string]$Path = '.',
    [string]$BlocklistFile = '',
    [switch]$History,
    [switch]$Quiet
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Path -PathType Container)) { Write-Host ('Not a folder: ' + $Path) -ForegroundColor Red; exit 2 }
$root = (Resolve-Path -LiteralPath $Path).Path.TrimEnd([char]92)

$terms = @()
if ($BlocklistFile) {
    if (-not (Test-Path -LiteralPath $BlocklistFile)) { Write-Host ('Blocklist not found: ' + $BlocklistFile) -ForegroundColor Red; exit 2 }
    $terms = @(Get-Content -LiteralPath $BlocklistFile -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
}
$findings = New-Object System.Collections.Generic.List[string]
function Add-Finding([string]$where, [string]$what) { $findings.Add($where + '   ' + $what) }

# ---- generic patterns (text)
$okUsers = 'public', 'default', 'default user', 'all users', 'username', 'user', 'you', 'yourname', 'name', 'x', 'administrator'
$rx = @(
    @{ Name = 'Windows user path'; Re = '[A-Za-z]:\\Users\\([A-Za-z0-9._ -]+)\\'; Check = { param($m) $okUsers -notcontains $m.Groups[1].Value.ToLowerInvariant() } },
    @{ Name = 'e-mail address'; Re = '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'; Check = { param($m) $v = $m.Value.ToLowerInvariant(); -not ($v -like '*noreply*' -or $v -like '*@example.*' -or $v -like '*@users.noreply.github.com') } },
    @{ Name = 'IPv4 address'; Re = '\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b'; Check = { param($m) $v = $m.Value; -not ($v -match '^(0\.|127\.|255\.|192\.0\.2\.|198\.51\.100\.|203\.0\.113\.)' -or $v -eq '1.0.0.0') } },
    @{ Name = 'MAC address'; Re = '\b[0-9A-Fa-f]{2}(?:[:-][0-9A-Fa-f]{2}){5}\b'; Check = { param($m) $true } },
    @{ Name = 'access token'; Re = '\bgh[pousr]_[A-Za-z0-9]{20,}\b|\bAKIA[0-9A-Z]{16}\b|\bxox[baprs]-[A-Za-z0-9-]{10,}\b'; Check = { param($m) $true } },
    @{ Name = 'private key'; Re = '-----BEGIN (?:RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----'; Check = { param($m) $true } },
    @{ Name = 'password assignment'; Re = '(?i)\b(?:password|passwd|pwd)\b\s*[=:]\s*[''"]([^''"\s]{4,})[''"]'; Check = { param($m) $v = $m.Groups[1].Value.ToLowerInvariant(); -not ($v -match '^(change-?me|placeholder|your.?password|test.?pass.*|password|secret|example|xxxx+|\*+|prompt|config|env)$' -or $v -like '*$*' -or $v -like '<*') } }
)

function Test-TextBytes([byte[]]$b) { for ($i = 0; $i -lt [math]::Min($b.Length, 4000); $i++) { if ($b[$i] -eq 0) { return $false } }; return $true }

$files = Get-ChildItem -LiteralPath $root -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { ($_.FullName.Substring($root.Length) -notmatch '^[\\/](\.git|tests[\\/]\.work)[\\/]') }
$scanned = 0
foreach ($f in $files) {
    $scanned++
    $rel = $f.FullName.Substring($root.Length + 1)
    $bytes = [IO.File]::ReadAllBytes($f.FullName)
    # file names too
    foreach ($t in $terms) { if ($rel.IndexOf($t, [StringComparison]::OrdinalIgnoreCase) -ge 0) { Add-Finding $rel ('file name contains blocklisted "' + $t + '"') } }
    # blocklist in the bytes, UTF-8 and UTF-16 (covers binaries, icons, executables)
    if ($terms.Count -gt 0) {
        $a = [Text.Encoding]::UTF8.GetString($bytes); $u = [Text.Encoding]::Unicode.GetString($bytes)
        foreach ($t in $terms) {
            if ($a.IndexOf($t, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or $u.IndexOf($t, [StringComparison]::OrdinalIgnoreCase) -ge 0) { Add-Finding $rel ('contains blocklisted "' + $t + '"') }
        }
    }
    if (-not (Test-TextBytes $bytes)) {
        if ($f.Extension -match '^\.(exe|dll)$') { Add-Finding $rel 'binary program in the repository (build artefacts embed paths and names; ship source instead)' }
        continue
    }
    $text = [Text.Encoding]::UTF8.GetString($bytes)
    foreach ($r in $rx) {
        foreach ($m in [regex]::Matches($text, $r.Re)) {
            if (& $r.Check $m) {
                $line = ($text.Substring(0, $m.Index) -split "`n").Count
                Add-Finding ($rel + ':' + $line) ($r.Name + ': ' + $m.Value.Substring(0, [math]::Min(60, $m.Value.Length)))
            }
        }
    }
}

# ---- git history
$commits = 0
if ($History) {
    if (-not (Test-Path -LiteralPath (Join-Path $root '.git'))) { Write-Host 'No .git folder: history not scanned.' -ForegroundColor Yellow }
    else {
        Push-Location $root
        try {
            $meta = @(git log --all --format='%H|%an|%ae|%cn|%ce|%s|%b' 2>$null)
            $commits = @(git rev-list --all 2>$null).Count
            $patch = (git log --all -p --no-color 2>$null) -join "`n"
            $all = ($meta -join "`n") + "`n" + $patch
            foreach ($t in $terms) { if ($all.IndexOf($t, [StringComparison]::OrdinalIgnoreCase) -ge 0) { Add-Finding 'git history' ('contains blocklisted "' + $t + '"') } }
            foreach ($r in $rx) {
                foreach ($m in [regex]::Matches($all, $r.Re)) { if (& $r.Check $m) { Add-Finding 'git history' ($r.Name + ': ' + $m.Value.Substring(0, [math]::Min(60, $m.Value.Length))); break } }
            }
        } finally { Pop-Location }
    }
}

$uniq = @($findings | Select-Object -Unique)
if (-not $Quiet) {
    $extra = ''; if ($History) { $extra = ', ' + $commits + ' commit(s)' }
    Write-Host ('leak-scan: ' + $scanned + ' file(s)' + $extra + ', ' + $terms.Count + ' blocklist word(s)') -ForegroundColor White
}
if ($uniq.Count -eq 0) { if (-not $Quiet) { Write-Host 'CLEAN: nothing found.' -ForegroundColor Green }; exit 0 }
foreach ($f in $uniq) { Write-Host ('  FOUND  ' + $f) -ForegroundColor Red }
Write-Host ('' + $uniq.Count + ' finding(s).') -ForegroundColor Red
exit 1
