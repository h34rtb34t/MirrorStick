<#
  sync.ps1 - one-way mirror of the source folder into the mirror folder, with a safety archive.

  SOURCE   read only, never written
  MIRROR   becomes an exact copy of the source
  ARCHIVE  one zip per run (AES-256 if you chose a password): the OLD version of every file that was replaced and
           every file that was removed

  new in the source      copied to the mirror
  changed in the source  the OLD mirror version goes into the zip, then the new version replaces it
  gone from the source   the mirror copy goes into the zip, then is removed from the mirror (the source is untouched)
  moved or renamed       detected (same size + same time, unique) and moved inside the mirror: nothing copied, nothing zipped
  everything else in the storage folder, outside the mirror and the archive folders, is never touched.

  Options:  -Dry        show the plan, change nothing
            -Help       this help
  Run  MirrorStick.cmd  once first: it asks the setup questions and writes config\mirrorstick.json.
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [string]$Source = '',
    [string]$Dest = '',
    [string]$Archive = '',
    [string]$SevenZip = '',
    [string]$Password = '',
    [int]$MinPct = -1,
    [int]$Threads = -1,
    [int]$BatchMB = -1,
    [switch]$Dry,
    [switch]$AnyDrive,                  # accept a source drive that is not a network drive and skip the server check
    [switch]$PinServer,                 # record the server behind the source as the one to trust (also to accept a new one on purpose)
    [string]$ServerId = '',             # tests: pretend the source belongs to this server
    [Alias('h', '?')][switch]$Help,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest      # anything else typed (for example --help) is caught here, never run as a sync
)
$ErrorActionPreference = 'Stop'
$libDir = Join-Path $PSScriptRoot 'lib'
foreach ($f in 'core', 'longio', 'sevenzip', 'guard', 'plugins') { . (Join-Path $libDir ($f + '.ps1')) }
Set-MSContext 'sync'

# ---------------------------------------------------------------- help, set-up check, guard
$badArgs = @(); $wantHelp = [bool]$Help
foreach ($a in @($Rest)) { if ($a -match '^(--?help|-h|/[?]|-[?]|help|[?])$') { $wantHelp = $true } elseif ($a) { $badArgs += $a } }
if ($wantHelp -or $badArgs.Count -gt 0) {
    if ($badArgs.Count -gt 0) { Write-Host ('Unknown option: ' + ($badArgs -join ' ') + '   (nothing was done)') -ForegroundColor Red; Write-Host '' }
    Write-Host 'MirrorStick sync - mirror the source folder into the mirror folder (the source is only read, never changed)' -ForegroundColor White
    Write-Host ''
    Write-Host 'USAGE' -ForegroundColor Cyan
    Write-Host '  sync                  run the sync'
    Write-Host '  sync -Dry             show the plan, change nothing'
    Write-Host '  sync -h               this help      (also: -Help, --help, help)'
    Write-Host ''
    Write-Host 'WHAT IT DOES' -ForegroundColor Cyan
    Write-Host '  new in the source        copied to the mirror'
    Write-Host '  changed in the source    the old mirror version goes into a zip, then the new one replaces it'
    Write-Host '  gone from the source     archived into the zip, then removed from the mirror (the source is untouched)'
    Write-Host '  moved or renamed         detected, moved inside the mirror, nothing copied'
    Write-Host ''
    Write-Host 'SAFETY' -ForegroundColor Cyan
    Write-Host '  It stops and changes nothing if the source is not reachable, is empty, or has less than the configured percentage of the files'
    Write-Host '  the mirror has (default 80%). Files outside the mirror and archive folders are never touched.'
    Write-Host ''
    Write-Host 'OTHER OPTIONS' -ForegroundColor Cyan
    Write-Host '  -PinServer  record the server behind the source as the one to trust (network drives)'
    Write-Host '  -AnyDrive   accept a source drive that is not a network drive, and skip the server check'
    Write-Host '  -MinPct N   safety threshold in percent'
    if ($badArgs.Count -gt 0) { exit 2 } else { exit 0 }
}
if (-not (Test-MSConfigExists) -and -not $Source) {
    Write-Host 'MirrorStick is not set up yet. Open MirrorStick.cmd once: it asks a few questions and saves your settings.' -ForegroundColor Yellow
    exit 2
}
try { $cfg = Get-MSConfig } catch { Write-Host ('STOP: ' + $_.Exception.Message) -ForegroundColor Red; exit 2 }
if (-not (Assert-MSMachine 'sync')) { exit 2 }
Import-MSPlugins 'sync'

# ---------------------------------------------------------------- setup
$paths = Get-MSPaths $cfg
if (-not $Source)  { $Source = $paths.Source }
if (-not $Dest)    { $Dest = $paths.Mirror }
if (-not $Archive) { $Archive = $paths.Archive }
if ($MinPct -lt 0)   { $MinPct = [int]$cfg.safety.minPercent }
if ($Threads -lt 1)  { $Threads = [int]$cfg.sync.threads }
if ($BatchMB -lt 1)  { $BatchMB = [int]$cfg.archive.batchMB }
if (-not $SevenZip)  { $SevenZip = Get-MSSevenZip }
$BS = [char]92
$Source  = $Source.TrimEnd($BS)
$Dest    = $Dest.TrimEnd($BS)
$Archive = $Archive.TrimEnd($BS)
$Stamp   = Get-Date -Format 'yyyy-MM-dd_HHmmss'
$LogDir  = Join-Path $Archive 'log'
$Marker  = Join-Path $Archive 'run-in-progress.txt'
$Status  = Join-Path $Archive 'last-run.txt'
$script:Log = New-Object System.Collections.Generic.List[string]
$script:Parts = New-Object System.Collections.Generic.List[string]
$script:Zips  = New-Object System.Collections.Generic.List[string]
$script:ErrCount = 0
$TolTicks  = 20000000L          # 2 s (FAT/exFAT time resolution)
$HourTicks = 36000000000L       # 1 h (daylight saving shift on FAT)

function Say([string]$msg, [string]$color = 'Gray') {
    Write-Host $msg -ForegroundColor $color
    $script:Log.Add((Get-Date -Format 'HH:mm:ss') + '  ' + $msg)
}
function LogOnly([string]$msg) { $script:Log.Add((Get-Date -Format 'HH:mm:ss') + '  ' + $msg) }
function Show-List($items, [string]$tag, [string]$color) {
    $n = 0
    foreach ($i in $items) {
        $n++
        LogOnly ($tag + ' ' + $i)
        if ($n -le 40) { Write-Host ('  ' + $tag + ' ' + $i) -ForegroundColor $color }
    }
    if ($n -gt 40) { Write-Host ('  ... and ' + ($n - 40) + ' more (all of them are in the log)') -ForegroundColor $color }
}
function SameTime([long]$a, [long]$b) {
    $d = [math]::Abs($a - $b)
    if ($d -le $TolTicks) { return $true }
    if ([math]::Abs($d - $HourTicks) -le $TolTicks) { return $true }
    return $false
}
function Norm([string]$p) { return ($p.TrimEnd($BS) + $BS).ToLowerInvariant() }
function Write-Logfile {
    try {
        if (-not (Test-Path -LiteralPath $LogDir)) { [void][IO.Directory]::CreateDirectory($LogDir) }
        [IO.File]::WriteAllLines((Join-Path $LogDir ($Stamp + '.log')), $script:Log.ToArray(), (New-Object Text.UTF8Encoding($true)))
    } catch { }
}
function Write-Status([string]$state, [string]$line) {
    try {
        if (-not (Test-Path -LiteralPath $Archive)) { [void][IO.Directory]::CreateDirectory($Archive) }
        $txt = @('state: ' + $state, 'time:  ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $line)
        [IO.File]::WriteAllLines($Status, $txt, (New-Object Text.UTF8Encoding($true)))
    } catch { }
}
function Remove-Parts { foreach ($p in $script:Parts) { try { [void][MSLongIO]::ForceDelete($p) } catch { } } }
function Force-Delete([string]$p) { $e = [MSLongIO]::ForceDelete($p); if ($e -ne 0) { throw ([MSLongIO]::Msg($e)) } }

# ---------------------------------------------------------------- main
$final = 2
$SrcIO = $Source; $DstIO = $Dest
try { Initialize-MSLongIO } catch { Write-Host ('STOP: cannot prepare the long-path helper: ' + $_.Exception.Message) -ForegroundColor Red; exit 2 }
try {
    Say ($cfg.appName + ' sync     ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) 'White'
    if ($Dry) { Say 'DRY RUN: nothing will be changed' 'Yellow' }
    if (-not $Source) { throw 'STOP: no source folder is set. Run the setup (open MirrorStick.cmd, then type  setup).' }
    Say ('source : ' + $Source) 'Gray'
    Say ('mirror : ' + $Dest) 'Gray'
    Say ('archive: ' + $Archive) 'Gray'

    # --- hard guards
    $ns = Norm $Source; $nd = Norm $Dest; $na = Norm $Archive
    if ($nd.StartsWith($ns) -or $ns.StartsWith($nd)) { throw 'STOP: the source and the mirror overlap. Nothing done.' }
    if ($na.StartsWith($ns) -or $ns.StartsWith($na)) { throw 'STOP: the source and the archive overlap. Nothing done.' }
    if (-not $AnyDrive -and $cfg.source.requireNetworkDrive) {
        $isNet = $Source.StartsWith([string]$BS + [string]$BS)
        if (-not $isNet) { try { $isNet = ((New-Object IO.DriveInfo($Source.Substring(0, 1))).DriveType -eq 'Network') } catch { $isNet = $false } }
        if (-not $isNet) { throw ('STOP: ' + $Source.Substring(0, 2) + ' is not a network drive (the setting requires one). Nothing done.') }
    }
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) { throw ('STOP: the source folder is not reachable: ' + $Source + '. Nothing done.') }

    # --- is this the server we expect? Recorded on the first real run, compared on every run after that.
    $idFile = Join-Path (Get-MSDataDir) 'source-server.txt'
    if ($ServerId -or ($cfg.source.pinServer -and -not $AnyDrive) -or $PinServer) {
        $cur = $ServerId
        if (-not $cur) { $cur = Get-MSServerId $Source }
        if (-not $cur) { throw ('STOP: cannot read which server ' + $Source.Substring(0, 2) + ' belongs to. Nothing done.') }
        $cur = $cur.Trim().ToLowerInvariant()
        $saved = ''
        if (Test-Path -LiteralPath $idFile) { $saved = ((Get-Content -LiteralPath $idFile -Encoding UTF8 | Select-Object -First 1) + '').Trim().ToLowerInvariant() }
        if ($PinServer) {
            if ($Dry) { Say ('DRY RUN: would record the source server as ' + $cur) 'Yellow' }
            else { [IO.File]::WriteAllText($idFile, $cur + [Environment]::NewLine, (New-Object Text.UTF8Encoding($true))); Say ('Source server recorded: ' + $cur + '   From now on only this server is accepted.') 'Cyan' }
            $final = 0
            return
        }
        if ($saved -and $saved -ne $cur) {
            Write-MSVisit ('wrong source server: ' + $cur + ' (expected ' + $saved + ')')
            throw ('STOP: the source belongs to ' + $cur + ' but this setup expects ' + $saved + '. Nothing done. (To accept the new server on purpose run: sync -PinServer)')
        }
        if (-not $saved) {
            if ($Dry) { Say ('source server ' + $cur + ' is not recorded yet; the first real run records it') 'Yellow' }
            else { [IO.File]::WriteAllText($idFile, $cur + [Environment]::NewLine, (New-Object Text.UTF8Encoding($true))); Say ('Source server recorded: ' + $cur + '   From now on only this server is accepted.') 'Cyan' }
        } else { LogOnly ('source server matches: ' + $cur) }
    }
    if (-not (Test-Path -LiteralPath $Dest)) {
        if ($Dry) { Say 'the mirror folder does not exist yet (first run)' 'Yellow' } else { [void][IO.Directory]::CreateDirectory($Dest) }
    }
    if (Test-Path -LiteralPath $Marker) {
        Say 'The previous sync was interrupted (stick pulled out or window closed). Leftovers are cleaned and everything is re-checked.' 'Yellow'
    }
    Invoke-MSHook 'SyncStart' @{ Source = $Source; Mirror = $Dest; Archive = $Archive; Dry = [bool]$Dry }

    # --- scan both sides in parallel
    $scanBlock = {
        param($root)
        New-Object PSObject -Property @{ R = [MSLongIO]::Scan($root) }
    }
    Say 'scanning the source and the mirror ...' 'Gray'
    $t0 = Get-Date
    $psS = [powershell]::Create(); [void]$psS.AddScript($scanBlock).AddArgument($SrcIO); $hS = $psS.BeginInvoke()
    $psD = [powershell]::Create(); [void]$psD.AddScript($scanBlock).AddArgument($DstIO); $hD = $psD.BeginInvoke()
    $rS = $psS.EndInvoke($hS)[0].R; $rD = $psD.EndInvoke($hD)[0].R
    $psS.Dispose(); $psD.Dispose()
    $srcFiles = $rS.Files; $dstFiles = $rD.Files
    $srcDirs  = $rS.Dirs;  $dstDirs  = $rD.Dirs
    Say ('scan done in ' + [int]((Get-Date) - $t0).TotalSeconds + ' s:  source ' + $srcFiles.Count + ' files,  mirror ' + $dstFiles.Count + ' files') 'Gray'
    # a folder that cannot be read is SKIPPED on both sides (so nothing in it is ever treated as deleted or new)
    $skip = New-Object System.Collections.Generic.List[string]
    foreach ($r in @($rS, $rD)) {
        if ($r.ErrDirs -contains '') { foreach ($e in ($r.Errors | Select-Object -First 3)) { Say ('  cannot read: ' + $e) 'Red' }; throw 'STOP: the top folder itself could not be read. Nothing done.' }
        foreach ($e in $r.Errors) { Say ('  cannot read (skipped): ' + $e) 'Red'; $script:ErrCount++ }
        foreach ($e in $r.ErrDirs) { $skip.Add($e.ToLowerInvariant() + $BS) }
    }
    function InSkipped([string]$k) { $lk = $k.ToLowerInvariant(); foreach ($s in $skip) { if ($lk.StartsWith($s)) { return $true } }; return $false }

    # leftovers of an interrupted run (temporary names are a tilde + 6 hex digits)
    $stale = @($dstFiles.Keys | Where-Object { ([IO.Path]::GetFileName($_)) -match '^~[0-9a-f]{6}$' })
    foreach ($k in $stale) {
        [void]$dstFiles.Remove($k)
        if (-not $Dry) { try { Force-Delete ($DstIO + $k) } catch { } }
    }
    if ($stale.Count -gt 0) { Say ('cleaned ' + $stale.Count + ' half-copied leftover file(s) of the interrupted run') 'Yellow' }

    # --- safety stops
    if ($srcFiles.Count -eq 0) { throw 'STOP: the source folder is empty. Nothing done.' }
    if ($dstFiles.Count -gt 0 -and $srcFiles.Count -lt ($MinPct / 100.0) * $dstFiles.Count) {
        throw ('STOP: the source has only ' + $srcFiles.Count + ' files but the mirror has ' + $dstFiles.Count + ' (less than ' + $MinPct + '%). Looks like a half-listed or wrong source. Nothing done.')
    }

    # --- classify
    $new  = New-Object System.Collections.Generic.List[string]
    $chg  = New-Object System.Collections.Generic.List[string]
    $gone = New-Object System.Collections.Generic.List[string]
    $same = 0
    foreach ($k in $srcFiles.Keys) {
        if ($dstFiles.ContainsKey($k)) {
            $a = $srcFiles[$k]; $b = $dstFiles[$k]
            if ($a[0] -ne $b[0] -or -not (SameTime $a[1] $b[1])) { $chg.Add($k) } else { $same++ }
        } elseif (-not (InSkipped $k)) { $new.Add($k) }
    }
    foreach ($k in $dstFiles.Keys) { if (-not $srcFiles.ContainsKey($k) -and -not (InSkipped $k)) { $gone.Add($k) } }

    # --- moves / renames: gone (mirror) paired with new (source), unique 1:1, same size + same time
    $moves = New-Object System.Collections.Generic.List[object]
    $goneSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($k in $gone) { [void]$goneSet.Add($k) }
    $newSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($k in $new) { [void]$newSet.Add($k) }
    # pass 1: same file name and size
    $gg = @{}; foreach ($k in $gone) { $key = ([IO.Path]::GetFileName($k)).ToLowerInvariant() + '|' + $dstFiles[$k][0]; if (-not $gg.ContainsKey($key)) { $gg[$key] = New-Object System.Collections.Generic.List[string] }; $gg[$key].Add($k) }
    $nn = @{}; foreach ($k in $new)  { $key = ([IO.Path]::GetFileName($k)).ToLowerInvariant() + '|' + $srcFiles[$k][0]; if (-not $nn.ContainsKey($key)) { $nn[$key] = New-Object System.Collections.Generic.List[string] }; $nn[$key].Add($k) }
    foreach ($key in @($gg.Keys)) {
        if ($nn.ContainsKey($key) -and $gg[$key].Count -eq 1 -and $nn[$key].Count -eq 1) {
            $g = $gg[$key][0]; $n = $nn[$key][0]
            if (SameTime $dstFiles[$g][1] $srcFiles[$n][1]) { $moves.Add(@($g, $n)); [void]$goneSet.Remove($g); [void]$newSet.Remove($n) }
        }
    }
    # pass 2: renamed (any name), same size >= 1 KB, only one candidate each side
    $gs = @{}; foreach ($k in $goneSet) { $sz = $dstFiles[$k][0]; if ($sz -ge 1024) { if (-not $gs.ContainsKey($sz)) { $gs[$sz] = New-Object System.Collections.Generic.List[string] }; $gs[$sz].Add($k) } }
    $ns2 = @{}; foreach ($k in $newSet) { $sz = $srcFiles[$k][0]; if ($sz -ge 1024) { if (-not $ns2.ContainsKey($sz)) { $ns2[$sz] = New-Object System.Collections.Generic.List[string] }; $ns2[$sz].Add($k) } }
    foreach ($sz in @($gs.Keys)) {
        if ($ns2.ContainsKey($sz) -and $gs[$sz].Count -eq 1 -and $ns2[$sz].Count -eq 1) {
            $g = $gs[$sz][0]; $n = $ns2[$sz][0]
            if (SameTime $dstFiles[$g][1] $srcFiles[$n][1]) { $moves.Add(@($g, $n)); [void]$goneSet.Remove($g); [void]$newSet.Remove($n) }
        }
    }
    $gone = New-Object System.Collections.Generic.List[string]; foreach ($k in $goneSet) { $gone.Add($k) }
    $new  = New-Object System.Collections.Generic.List[string]; foreach ($k in $newSet)  { $new.Add($k) }

    # --- FAT32 size limit
    $limit = [long]::MaxValue
    try { if ((New-Object IO.DriveInfo($Dest.Substring(0, 1))).DriveFormat -eq 'FAT32') { $limit = 4294967295L } } catch { }
    $tooBig = New-Object System.Collections.Generic.List[string]
    foreach ($k in @($new)) { if ($srcFiles[$k][0] -gt $limit) { $tooBig.Add($k); [void]$new.Remove($k) } }
    foreach ($k in @($chg)) { if ($srcFiles[$k][0] -gt $limit) { $tooBig.Add($k); [void]$chg.Remove($k) } }

    # --- directories
    $newDirs  = @($srcDirs | Where-Object { -not $dstDirs.Contains($_) -and -not (InSkipped ($_ + $BS + 'x')) })
    $goneDirs = @($dstDirs | Where-Object { -not $srcDirs.Contains($_) -and -not (InSkipped ($_ + $BS + 'x')) } | Sort-Object { $_.Length } -Descending)

    # --- plan
    Say '' 'Gray'
    Say 'PLAN' 'White'
    Show-List ($new  | Sort-Object) 'NEW     ' 'Green'
    Show-List ($chg  | Sort-Object) 'CHANGED ' 'Yellow'
    Show-List ($moves | ForEach-Object { $_[0] + '  ->  ' + $_[1] }) 'MOVED   ' 'Cyan'
    Show-List ($gone | Sort-Object) 'REMOVED ' 'Red'
    if ($tooBig.Count -gt 0) { Show-List $tooBig 'TOO BIG FOR FAT32 (4 GB), skipped:' 'Red' }
    $archCount = $chg.Count + $gone.Count
    Say ('plan: ' + $new.Count + ' new, ' + $chg.Count + ' changed, ' + $gone.Count + ' removed, ' + $moves.Count + ' moved, ' + $archCount + ' to archive, ' + $same + ' unchanged') 'White'
    Invoke-MSHook 'PlanReady' @{ New = $new.ToArray(); Changed = $chg.ToArray(); Removed = $gone.ToArray(); Moved = $moves.ToArray(); Unchanged = $same; Dry = [bool]$Dry }

    if ($Dry) {
        Say 'DRY RUN finished. Nothing was changed.' 'Yellow'
        $final = 0
        return
    }
    if ($new.Count + $chg.Count + $gone.Count + $moves.Count + $newDirs.Count + $goneDirs.Count -eq 0) {
        Say 'The mirror is already identical to the source. Nothing to do.' 'Green'
        Remove-Item -LiteralPath $Marker -Force -ErrorAction SilentlyContinue
        Write-Status 'OK' 'nothing to do'
        Invoke-MSHook 'SyncDone' @{ Summary = 'nothing to do'; ExitCode = 0 }
        $final = 0
        return
    }

    # --- the archive needs 7-Zip and, if encrypted, a password: check before touching anything
    $pw = $null
    if ($archCount -gt 0) {
        if (-not $SevenZip -or -not (Test-Path -LiteralPath $SevenZip)) { throw 'STOP: files must be archived but 7-Zip was not found. Run tools\Install-7zip.ps1 (or install 7-Zip). Nothing changed.' }
        if ($cfg.archive.encrypt) {
            $pw = Get-MSArchivePassword $Password
            if (-not $pw) { throw 'STOP: the archive password is needed. Set it with  setup,  or give the environment variable MIRRORSTICK_PASSWORD. Nothing changed.' }
        }
    }

    # --- free space
    $copyBytes = 0L; foreach ($k in $new) { $copyBytes += $srcFiles[$k][0] }; foreach ($k in $chg) { $copyBytes += $srcFiles[$k][0] }
    $archBytes = 0L; foreach ($k in $chg) { $archBytes += $dstFiles[$k][0] }; foreach ($k in $gone) { $archBytes += $dstFiles[$k][0] }
    $free = (New-Object IO.DriveInfo($Dest.Substring(0, 1))).AvailableFreeSpace
    $need = $copyBytes + $archBytes + [long](($copyBytes + $archBytes) * 0.02) + 50MB
    Say ('space: need about ' + [math]::Round($need / 1GB, 2) + ' GB, ' + [math]::Round($free / 1GB, 2) + ' GB free') 'Gray'
    if ($need -gt $free) { throw 'STOP: not enough free space. Nothing changed.' }

    # --- marker
    [void][IO.Directory]::CreateDirectory($Archive)
    [void][IO.Directory]::CreateDirectory($LogDir)
    [IO.File]::WriteAllText($Marker, 'run started ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + [Environment]::NewLine)
    Invoke-MSHook 'BeforeApply' @{ New = $new.Count; Changed = $chg.Count; Removed = $gone.Count; Moved = $moves.Count }

    # ============ PHASE A: copy new + changed to temporary names (parallel) ============
    $work = New-Object System.Collections.Generic.List[object]
    # temporary name = same folder, tilde + 6 hex digits (short, so it never breaks the 260-character path limit)
    $tmpMap = @{}; $cnt = 0
    foreach ($k in (@($new) + @($chg))) {
        $cnt++
        $tmpMap[$k] = $k.Substring(0, $k.LastIndexOf($BS)) + [string]$BS + '~' + $cnt.ToString('x6')
        $work.Add(@($k, $srcFiles[$k][0], $srcFiles[$k][1], $tmpMap[$k]))
    }
    $failed = New-Object System.Collections.Generic.List[string]
    $copied = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    if ($work.Count -gt 0) {
        Say ('copying ' + $work.Count + ' file(s), ' + [math]::Round($copyBytes / 1MB, 1) + ' MB, ' + $Threads + ' threads ...') 'White'
        $nT = [math]::Min($Threads, $work.Count)
        $sorted = @($work | Sort-Object { $_[1] } -Descending)   # @() so a single item stays one item
        $buckets = @(); for ($i = 0; $i -lt $nT; $i++) { $buckets += , (New-Object System.Collections.Generic.List[object]) }
        $i = 0; foreach ($w in $sorted) { $buckets[$i % $nT].Add($w); $i++ }
        $prog = New-Object 'long[]' ($nT * 2)
        $copyBlock = {
            param($items, $src, $dst, $prog, $idx)
            $res = New-Object System.Collections.Generic.List[string]
            foreach ($it in $items) {
                $rel = $it[0]; $s = $src + $rel; $t = $dst + $it[3]
                $ok = $false; $err = ''
                for ($try = 0; $try -lt 2 -and -not $ok; $try++) {
                    $e1 = [MSLongIO]::MkDirs($t.Substring(0, $t.LastIndexOf([char]92)))
                    if ($e1 -ne 0) { $err = [MSLongIO]::Msg($e1) }
                    else {
                        [void][MSLongIO]::ForceDelete($t)
                        $e2 = [MSLongIO]::Copy($s, $t)          # CopyFile keeps the modified time of the source
                        if ($e2 -eq 0) { $ok = $true } else { $err = [MSLongIO]::Msg($e2) }
                    }
                    if (-not $ok -and $try -eq 0) { Start-Sleep -Milliseconds 1000 }
                }
                if ($ok) { $res.Add('OK|' + $rel) } else { $res.Add('FAIL|' + $rel + '|' + $err) }
                $prog[$idx * 2] = $prog[$idx * 2] + 1
                $prog[$idx * 2 + 1] = $prog[$idx * 2 + 1] + [long]$it[1]
            }
            , $res
        }
        $runs = @()
        for ($i = 0; $i -lt $nT; $i++) {
            $ps = [powershell]::Create()
            [void]$ps.AddScript($copyBlock).AddArgument($buckets[$i]).AddArgument($SrcIO).AddArgument($DstIO).AddArgument($prog).AddArgument($i)
            $runs += @{ Ps = $ps; H = $ps.BeginInvoke() }
        }
        $tc = Get-Date
        while ($true) {
            $alive = 0; foreach ($r in $runs) { if (-not $r.H.IsCompleted) { $alive++ } }
            $d = 0L; $b = 0L; for ($i = 0; $i -lt $nT; $i++) { $d += $prog[$i * 2]; $b += $prog[$i * 2 + 1] }
            $pct = 100; if ($copyBytes -gt 0) { $pct = [int](100.0 * $b / $copyBytes) }
            if ($pct -gt 100) { $pct = 100 }
            Write-Progress -Activity 'Copying from the source' -Status ($d.ToString() + ' / ' + $work.Count + ' files   ' + [math]::Round($b / 1MB) + ' MB') -PercentComplete $pct
            if ($alive -eq 0) { break }
            Start-Sleep -Milliseconds 400
        }
        Write-Progress -Activity 'Copying from the source' -Completed
        foreach ($r in $runs) {
            foreach ($line in @($r.Ps.EndInvoke($r.H)[0])) {
                $p = ([string]$line).Split('|')
                if ($p[0] -eq 'OK') { [void]$copied.Add($p[1]); $script:Parts.Add($DstIO + $tmpMap[$p[1]]) }
                else { $failed.Add($p[1] + '   (' + $p[2] + ')') }
            }
            $r.Ps.Dispose()
        }
        Say ('copy done in ' + [int]((Get-Date) - $tc).TotalSeconds + ' s: ' + $copied.Count + ' ok, ' + $failed.Count + ' failed') 'Gray'
        if ($failed.Count -gt 0) {
            $script:ErrCount += $failed.Count
            Show-List $failed 'COULD NOT COPY (open in another program?), will be retried next run:' 'Red'
        }
    }
    # drop what failed from the plan
    $new2 = New-Object System.Collections.Generic.List[string]; foreach ($k in $new) { if ($copied.Contains($k)) { $new2.Add($k) } }
    $chg2 = New-Object System.Collections.Generic.List[string]; foreach ($k in $chg) { if ($copied.Contains($k)) { $chg2.Add($k) } }

    # ============ PHASE B: archive old versions + removed files into zips ============
    $toArch = New-Object System.Collections.Generic.List[object]
    foreach ($k in $chg2) { $toArch.Add(@($k, $dstFiles[$k][0], 'CHANGED')) }
    foreach ($k in $gone) { $toArch.Add(@($k, $dstFiles[$k][0], 'REMOVED')) }
    $archived = 0
    if ($toArch.Count -gt 0) {
        $batches = New-Object System.Collections.Generic.List[object]
        $cur = New-Object System.Collections.Generic.List[object]; $curBytes = 0L; $cap = [long]$BatchMB * 1MB
        foreach ($it in $toArch) {
            if ($cur.Count -gt 0 -and ($curBytes + $it[1]) -gt $cap) { $batches.Add($cur); $cur = New-Object System.Collections.Generic.List[object]; $curBytes = 0L }
            $cur.Add($it); $curBytes += $it[1]
        }
        if ($cur.Count -gt 0) { $batches.Add($cur) }
        Say ('archiving ' + $toArch.Count + ' file(s), ' + [math]::Round($archBytes / 1MB, 1) + ' MB, into ' + $batches.Count + ' zip(s) ...') 'White'
        $storeExt = '.zip', '.7z', '.rar', '.gz', '.jpg', '.jpeg', '.png', '.gif', '.mp4', '.mov', '.avi', '.mp3', '.docx', '.xlsx', '.pptx', '.pdf'
        $tmp = Join-Path $env:TEMP ('mirrorstick_' + $Stamp)
        [void][IO.Directory]::CreateDirectory($tmp)
        $enc = New-Object Text.UTF8Encoding($true)
        $bn = 0
        foreach ($batch in $batches) {
            $bn++
            $zipName = $Stamp; if ($batches.Count -gt 1) { $zipName += '_p' + $bn }
            $zip = Join-Path $Archive ($zipName + '.zip')
            $script:Zips.Add($zip)
            $lComp = New-Object System.Collections.Generic.List[string]; $lStore = New-Object System.Collections.Generic.List[string]; $lInfo = New-Object System.Collections.Generic.List[string]
            foreach ($it in $batch) {
                $relNo = $it[0].TrimStart($BS)
                if ($storeExt -contains ([IO.Path]::GetExtension($relNo).ToLowerInvariant())) { $lStore.Add($relNo) } else { $lComp.Add($relNo) }
                $lInfo.Add($it[2] + '  ' + $relNo)
            }
            $infoFile = Join-Path $tmp '_ARCHIVED_FILES.txt'
            [IO.File]::WriteAllLines($infoFile, $lInfo.ToArray(), $enc)
            [IO.File]::WriteAllLines((Join-Path $LogDir ($zipName + '_files.txt')), $lInfo.ToArray(), $enc)
            $jobs = @()
            if ($lComp.Count -gt 0)  { $f = Join-Path $tmp ('comp' + $bn + '.lst');  [IO.File]::WriteAllLines($f, $lComp.ToArray(), $enc);  $jobs += , @($Dest, ('-mx=' + [int]$cfg.archive.compression), $f) }
            if ($lStore.Count -gt 0) { $f = Join-Path $tmp ('store' + $bn + '.lst'); [IO.File]::WriteAllLines($f, $lStore.ToArray(), $enc); $jobs += , @($Dest, '-mx=0', $f) }
            $jobs += , @($tmp, '-mx=1', '')
            $cryptArgs = ''; if ($cfg.archive.encrypt) { $cryptArgs = '-mem=AES256 "-p' + $pw + '" ' }
            foreach ($jb in $jobs) {
                if ($jb[2]) { $target = '@"' + $jb[2] + '"' } else { $target = '"_ARCHIVED_FILES.txt"' }
                $argLine = 'a -tzip "' + $zip + '" ' + $cryptArgs + $jb[1] + ' -mmt=on -spd -scsUTF-8 -bso0 -bsp0 ' + $target
                $p = Start-Process -FilePath $SevenZip -ArgumentList $argLine -WorkingDirectory $jb[0] -NoNewWindow -Wait -PassThru
                if ($p.ExitCode -ne 0) { throw ('STOP: 7-Zip failed (exit code ' + $p.ExitCode + ') while archiving. Nothing was removed from the mirror.') }
            }
            if (-not (Test-Path -LiteralPath $zip)) { throw 'STOP: the zip was not created. Nothing was removed from the mirror.' }
            $archived += $batch.Count
            Say ('  zip ' + (Split-Path $zip -Leaf) + '  ' + $batch.Count + ' file(s)  ' + [math]::Round((Get-Item -LiteralPath $zip).Length / 1MB, 1) + ' MB') 'DarkYellow'
        }
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }

    # ============ PHASE C: apply (all zips are written, now change the mirror) ============
    Say 'applying changes to the mirror ...' 'White'
    $nMoved = 0
    foreach ($m in $moves) {
        $from = $DstIO + $m[0]; $to = $DstIO + $m[1]
        try {
            $e = [MSLongIO]::MkDirs($to.Substring(0, $to.LastIndexOf($BS))); if ($e -ne 0) { throw ([MSLongIO]::Msg($e)) }
            Force-Delete $to
            $e = [MSLongIO]::Move($from, $to); if ($e -ne 0) { throw ([MSLongIO]::Msg($e)) }
            $nMoved++
            Write-Host ('  MOVED   ' + $m[0] + '  ->  ' + $m[1]) -ForegroundColor Cyan
        } catch { $script:ErrCount++; Say ('  could not move ' + $m[0] + ' : ' + $_.Exception.Message) 'Red' }
    }
    $nRemoved = 0
    foreach ($k in $gone) {
        try { Force-Delete ($DstIO + $k); $nRemoved++; Write-Host ('  REMOVED ' + $k) -ForegroundColor Red }
        catch { $script:ErrCount++; Say ('  could not remove ' + $k + ' : ' + $_.Exception.Message) 'Red' }
    }
    $nNew = 0; $nChg = 0
    foreach ($k in $chg2) {
        try { Force-Delete ($DstIO + $k); $e = [MSLongIO]::Move(($DstIO + $tmpMap[$k]), ($DstIO + $k)); if ($e -ne 0) { throw ([MSLongIO]::Msg($e)) }; $nChg++; Write-Host ('  CHANGED ' + $k) -ForegroundColor Yellow }
        catch { $script:ErrCount++; Say ('  could not replace ' + $k + ' : ' + $_.Exception.Message) 'Red' }
    }
    foreach ($k in $new2) {
        try { Force-Delete ($DstIO + $k); $e = [MSLongIO]::Move(($DstIO + $tmpMap[$k]), ($DstIO + $k)); if ($e -ne 0) { throw ([MSLongIO]::Msg($e)) }; $nNew++; Write-Host ('  NEW     ' + $k) -ForegroundColor Green }
        catch { $script:ErrCount++; Say ('  could not place ' + $k + ' : ' + $_.Exception.Message) 'Red' }
    }
    foreach ($d in $newDirs) { try { [void][MSLongIO]::MkDirs($DstIO + $d) } catch { } }
    foreach ($d in $goneDirs) {
        try {
            $p = $DstIO + $d
            if ([MSLongIO]::DirExists($p) -and [MSLongIO]::DirEmpty($p)) { [void][MSLongIO]::RmDir($p) }
        } catch { }
    }
    Remove-Parts
    Remove-Item -LiteralPath $Marker -Force -ErrorAction SilentlyContinue

    # --- summary
    Say '' 'Gray'
    $sum = $nNew.ToString() + ' new, ' + $nChg + ' changed, ' + $nRemoved + ' removed, ' + $nMoved + ' moved, ' + $archived + ' archived, ' + $script:ErrCount + ' errors, ' + $same + ' unchanged'
    if ($script:ErrCount -eq 0 -and $tooBig.Count -eq 0) { Say ('DONE   ' + $sum) 'Green'; Say 'The mirror now matches the source. You can remove the stick.' 'Green'; $final = 0 }
    else { Say ('DONE WITH PROBLEMS   ' + $sum) 'Red'; Say 'Files listed in red were skipped. Run again later to catch them.' 'Red'; $final = 1 }
    if ($final -eq 0) { Write-Status 'OK' $sum } else { Write-Status 'OK WITH SKIPPED FILES' $sum }
    Invoke-MSHook 'SyncDone' @{ Summary = $sum; ExitCode = $final; New = $nNew; Changed = $nChg; Removed = $nRemoved; Moved = $nMoved; Archived = $archived; Errors = $script:ErrCount }
}
catch {
    $m = $_.Exception.Message
    if (-not $m.StartsWith('STOP:')) { $m = 'UNEXPECTED ERROR: ' + $m + '  (line ' + $_.InvocationInfo.ScriptLineNumber + ')' }
    Write-Host ''
    Say $m 'Red'
    if ($env:MIRRORSTICK_DEBUG) { Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray }       # set MIRRORSTICK_DEBUG=1 to see where an unexpected error came from
    Remove-Parts
    foreach ($z in $script:Zips) { try { if (Test-Path -LiteralPath $z) { Remove-Item -LiteralPath $z -Force } } catch { } }
    Remove-Item -LiteralPath $Marker -Force -ErrorAction SilentlyContinue
    if (-not $Dry) { Write-Status 'FAILED / STOPPED' $m }
    Invoke-MSHook 'SyncFailed' @{ Reason = $m }
    $final = 2
}
finally {
    if (-not $Dry) { Write-Logfile }
}
exit $final
