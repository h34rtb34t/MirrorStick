# status.ps1 - what the banner and the status command show.

function Test-MSPathReachable([string]$path, [int]$timeoutMs = 2500) {      # a dead network drive can hang for a long time, so ask with a time limit
    $ps = [powershell]::Create()
    [void]$ps.AddScript({ param($p) [System.IO.Directory]::Exists($p) }).AddArgument($path)
    $h = $ps.BeginInvoke()
    if ($h.AsyncWaitHandle.WaitOne($timeoutMs)) { $r = [bool]($ps.EndInvoke($h)[0]); $ps.Dispose(); return $r }
    return $null
}

function Get-MSStatus {
    $cfg = Get-MSConfig; $p = Get-MSPaths
    $s = [ordered]@{}
    if (-not $p.Source) { $s.Source = 'not set (run  setup)'; $s.SourceRole = 'warn' }
    else {
        $r = Test-MSPathReachable $p.Source
        if ($r -eq $true) { $s.Source = ($p.Source + '   reachable'); $s.SourceRole = 'good' }
        elseif ($r -eq $false) { $s.Source = ($p.Source + '   not reachable'); $s.SourceRole = 'bad' }
        else { $s.Source = ($p.Source + '   not answering'); $s.SourceRole = 'warn' }
    }
    $free = ''
    try { $di = New-Object System.IO.DriveInfo($p.Root.Substring(0, 1)); $free = ('   ' + $di.DriveFormat + '   free ' + [math]::Round($di.AvailableFreeSpace / 1GB, 1) + ' GB') } catch { }
    $s.Mirror = ($p.Mirror + $free); $s.MirrorRole = 'value'
    $s.LastRun = 'no run yet'; $s.LastRole = 'dim'
    $lr = Join-Path $p.Archive 'last-run.txt'
    if (Test-Path -LiteralPath $lr) {
        $state = ''; $time = ''; $sum = ''
        foreach ($l in @(Get-Content -LiteralPath $lr -Encoding UTF8)) { if ($l -like 'state:*') { $state = $l.Substring(6).Trim() } elseif ($l -like 'time:*') { $time = $l.Substring(5).Trim() } else { $sum = $l.Trim() } }
        $s.LastRun = ($time + '   ' + $state + '   ' + $sum)
        if ($state -eq 'OK') { $s.LastRole = 'good' } elseif ($state -like 'OK WITH*') { $s.LastRole = 'warn' } else { $s.LastRole = 'bad' }
    }
    $zips = @(Get-ChildItem -LiteralPath $p.Archive -Filter *.zip -ErrorAction SilentlyContinue)
    $bytes = 0L; foreach ($z in $zips) { $bytes += $z.Length }
    $enc = ''; if ($cfg.archive.encrypt) { $enc = '   AES-256' }
    $s.Archive = ('' + $zips.Count + ' zip(s), ' + [math]::Round($bytes / 1GB, 2) + ' GB' + $enc); $s.ArchiveRole = 'value'
    $s.Interrupted = Test-Path -LiteralPath (Join-Path $p.Archive 'run-in-progress.txt')
    return $s
}