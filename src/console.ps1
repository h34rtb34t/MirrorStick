<#
  console.ps1 - the MirrorStick console. Started by MirrorStick.cmd (dot-sourced, so the commands stay in the window).
  Type  help  for every command. Press B on an empty line to switch theme.
    -Test     print every theme once and exit (used by the tests)
    -Trust    register THIS machine (guard on); asks for the guard passphrase
#>
param([switch]$Test, [switch]$Trust, [string]$Passphrase = '')

$libDir = Join-Path $PSScriptRoot 'lib'
foreach ($f in 'core', 'sevenzip', 'guard', 'plugins', 'status', 'themes', 'layouts', 'logo', 'setup') { . (Join-Path $libDir ($f + '.ps1')) }
$script:MSTest = [bool]$Test
$script:MSSrcDir = $PSScriptRoot
Set-MSContext 'console'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
Enable-MSVt

# ------------------------------------------------------------------ registering a machine works even when the guard would refuse it
if ($Trust) {
    if (-not (Test-MSGuardEnabled)) { Write-Host 'The machine guard is off, so there is nothing to register. Turn it on with the setup.' -ForegroundColor Yellow; return }
    if (-not (Confirm-MSPassphrase $Passphrase 'register this machine')) { Show-MSGuardStop 'wrong passphrase while registering a machine'; return }
    $meTrust = Add-MSTrusted
    Write-Host ('This machine is now registered: ' + $meTrust.Name + '   (' + $env:USERDOMAIN + '\' + $env:USERNAME + ')') -ForegroundColor Green
    return
}

# ------------------------------------------------------------------ first run: ask the questions
if (-not $Test -and -not (Test-MSConfigExists)) { [void](Invoke-MSSetup) }
if (-not $Test) {
    if (-not (Assert-MSMachine 'console')) { Start-Sleep -Seconds 8; exit }
}
[void](Use-MSTheme (Get-MSConfig).theme)
Import-MSPlugins 'console'

# ------------------------------------------------------------------ your own commands (commands\*.ps1)
$script:MSUserCommands = [ordered]@{}
$cmdDir = Join-Path (Get-MSRoot) 'commands'
if (Test-Path -LiteralPath $cmdDir) {
    foreach ($cf in (Get-ChildItem -LiteralPath $cmdDir -Filter '*.ps1' -File | Sort-Object Name)) {
        $beforeFns = @(Get-ChildItem function: | ForEach-Object { $_.Name })
        try { . $cf.FullName } catch { Write-Host ('  command file ' + $cf.Name + ' failed: ' + $_.Exception.Message) -ForegroundColor DarkYellow }
        foreach ($fn in @(Get-ChildItem function: | ForEach-Object { $_.Name })) {
            if ($beforeFns -notcontains $fn) { $syn = ''; try { $syn = [string](Get-Help $fn -ErrorAction SilentlyContinue).Synopsis } catch { }; if ($syn -match '^\s*$' -or $syn -like "$fn *") { $syn = '' }; $script:MSUserCommands[$fn] = $syn }
        }
    }
}

# ------------------------------------------------------------------ commands
function Get-MSPs { return (Get-Process -Id $PID).Path }          # the same PowerShell that runs this console (5.1 or 7)

function sync {
    & (Get-MSPs) -NoProfile -ExecutionPolicy Bypass -File (Join-Path $script:MSSrcDir 'sync.ps1') @args
    Out-MSAnsi ''
    Write-MSLine '  Done. Type  status  for the summary, or  b  for the next theme.' 'dim'
}
function plan { sync -Dry }
function status { Show-MSBanner -NoClear }
function banner { [void](Switch-MSNextTheme); Show-MSBanner }
function b { banner }
function theme {
    param([string]$Id = '')
    $all = @(Get-MSThemes)
    if (-not $Id) {
        Out-MSAnsi ''
        $cur = (Get-MSCurrentTheme).Id
        foreach ($t in $all) { $mark = '  '; if ($t.Id -eq $cur) { $mark = '> ' }; Out-MSAnsi (Format-MSRow @((Seg ('  ' + $mark + $t.Id.PadRight(14)) 'accent'), (Seg ($t.Name + '   (' + $t.Layout + ')') 'label'))) }
        Write-MSLine '  theme <id>  switches and remembers it' 'dim'
        Out-MSAnsi ''
        return
    }
    if (-not ($all | Where-Object { $_.Id -eq $Id })) { Write-MSLine ('  No theme "' + $Id + '". Type  theme  to list them.') 'bad'; return }
    [void](Use-MSTheme $Id)
    $cfg = Get-MSConfig; $cfg.theme = $Id; Save-MSConfig $cfg
    Show-MSBanner
}
function themes { theme }
function setup { [void](Invoke-MSSetup); [void](Use-MSTheme (Get-MSConfig).theme); Show-MSBanner }
function config {
    param([string]$Key = '', [string]$Value = '')
    if (-not $Key) {
        Out-MSAnsi ''
        Write-MSLine ('  ' + (Get-MSConfigPath)) 'dim'
        foreach ($line in ((Get-MSConfigDisplay) | ConvertTo-Json -Depth 8).Split("`n")) { Write-MSLine ('  ' + $line.TrimEnd()) 'label' }
        Write-MSLine '  config <key> <value>   changes one setting, for example  config storage.copyFolder Backup' 'dim'
        Out-MSAnsi ''
        return
    }
    try { Set-MSConfigValue $Key $Value; Write-MSLine ('  ' + $Key + ' = ' + $Value) 'good' } catch { Write-MSLine ('  ' + $_.Exception.Message) 'bad' }
}
function plugins {
    param([string]$Action = '', [string]$Id = '')
    if ($Action -eq 'enable' -or $Action -eq 'disable') {
        try { Set-MSPluginEnabled $Id ($Action -eq 'enable'); Write-MSLine ('  Plugin ' + $Id + ' ' + $Action + 'd. It takes effect the next time the console starts.') 'good' } catch { Write-MSLine ('  ' + $_.Exception.Message) 'bad' }
        return
    }
    Out-MSAnsi ''
    $list = @(Get-MSPlugins)
    if ($list.Count -eq 0) { Write-MSLine '  No plugins installed. Put one in the plugins folder (see docs\PLUGINS.md).' 'dim' }
    foreach ($p in $list) {
        $state = 'off'; $col = 'dim'; if ($p.Enabled) { $state = 'ON '; $col = 'good' }
        Out-MSAnsi (Format-MSRow @((Seg ('  ' + $state + '  ') $col), (Seg $p.Id.PadRight(18) 'accent'), (Seg ($p.Name + '  ' + $p.Version + '   ' + $p.Description) 'label')))
    }
    if ($script:MSPluginErrors.Count -gt 0) { foreach ($e in $script:MSPluginErrors) { Write-MSLine ('  ! ' + $e) 'warn' } }
    Write-MSLine '  plugins enable <id>  /  plugins disable <id>      (a plugin runs with your rights: read it first)' 'dim'
    Out-MSAnsi ''
}
function version { Write-MSLine ('  MirrorStick ' + (Get-MSVersion)) 'white' }

function archive {            # open the archive folder
    $p = (Get-MSPaths).Archive
    if (Test-Path -LiteralPath $p) { Start-Process explorer.exe -ArgumentList ('"' + $p + '"') } else { Write-MSLine '  No archive folder yet.' 'dim' }
}
function files {              # open the mirror folder
    $p = (Get-MSPaths).Mirror
    if (Test-Path -LiteralPath $p) { Start-Process explorer.exe -ArgumentList ('"' + $p + '"') } else { Write-MSLine '  The mirror is not on disk yet: run  sync  first.' 'warn' }
}
function Get-MSArchiveZips { return @(Get-ChildItem -LiteralPath (Get-MSPaths).Archive -Filter *.zip -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending) }
function zips {
    $z = Get-MSArchiveZips
    Out-MSAnsi ''
    if ($z.Count -eq 0) { Write-MSLine '  No archive yet: nothing has been replaced or removed.' 'dim'; Out-MSAnsi ''; return }
    $tot = 0L; foreach ($x in $z) { $tot += $x.Length }
    Write-MSLine ('  ' + $z.Count + ' archive(s), ' + [math]::Round($tot / 1MB, 1) + ' MB.   ziplist N  shows what is inside,   extract N text  restores files') 'label'
    Out-MSAnsi ''
    $k = 0
    foreach ($x in $z) { $k++; Out-MSAnsi (Format-MSRow @((Seg ('  ' + $k).PadRight(5) 'dim'), (Seg $x.Name.PadRight(34) 'value'), (Seg ([string]$x.LastWriteTime).PadRight(22) 'label'), (Seg ([math]::Round($x.Length / 1MB, 1).ToString() + ' MB') 'label'))) }
    Out-MSAnsi ''
}
function ziplist {
    param([int]$n = 0, [string]$filter = '')
    $z = Get-MSArchiveZips; $sz = Get-MSSevenZip
    if ($n -lt 1 -or $n -gt $z.Count) { Write-MSLine '  Usage: ziplist N [text]      (N from  zips)' 'label'; return }
    if (-not $sz) { Write-MSLine '  7-Zip was not found (tools\Install-7zip.ps1).' 'bad'; return }
    $pw = Get-MSArchivePassword ''
    $argv = @('l'); if ($pw) { $argv += ('-p' + $pw) }; $argv += $z[$n - 1].FullName
    $out = @(& $sz @argv 2>&1 | ForEach-Object { [string]$_ })
    $rows = @($out | Where-Object { $_ -match '^\d{4}-\d\d-\d\d ' })
    if ($filter) { $rows = @($rows | Where-Object { $_ -like ('*' + $filter + '*') }) }
    Out-MSAnsi ''
    foreach ($r in $rows) { Write-MSLine ('  ' + $r) 'value' }
    Write-MSLine ('  ' + $rows.Count + ' entr(ies)  in  ' + $z[$n - 1].Name) 'dim'
    Out-MSAnsi ''
}
function extract {
    param([int]$n = 0, [string]$text = '')
    $z = Get-MSArchiveZips; $sz = Get-MSSevenZip
    if ($n -lt 1 -or $n -gt $z.Count -or -not $text) { Write-MSLine '  Usage: extract N text      restores every file whose path contains text, from archive N (see  zips)' 'label'; return }
    if (-not $sz) { Write-MSLine '  7-Zip was not found (tools\Install-7zip.ps1).' 'bad'; return }
    $pw = Get-MSArchivePassword ''
    $dest = Join-Path (Join-Path (Get-MSPaths).Root '_RESTORED') ([IO.Path]::GetFileNameWithoutExtension($z[$n - 1].Name) + '_' + (Get-Date -Format 'HHmmssfff'))
    [void](New-Item -ItemType Directory -Force -Path $dest)
    $argv = @('x', '-y'); if ($pw) { $argv += ('-p' + $pw) }; $argv += ('-o' + $dest); $argv += $z[$n - 1].FullName; $argv += ('-ir!*' + $text + '*')
    & $sz @argv 2>&1 | Out-Null
    $got = @(Get-ChildItem -LiteralPath $dest -Recurse -File -ErrorAction SilentlyContinue)
    Out-MSAnsi ''
    if ($got.Count -eq 0) {
        Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
        Write-MSLine ('  Nothing matched.  (use  ziplist ' + $n + '  to see the names)') 'warn'
    } else {
        Write-MSLine ('  Restored ' + $got.Count + ' file(s) into  ' + $dest) 'good'
        if (-not $script:MSTest) { Start-Process explorer.exe -ArgumentList ('"' + $dest + '"') }
    }
    Out-MSAnsi ''
}
function log {
    param([int]$lines = 40)
    $d = Join-Path (Get-MSPaths).Archive 'log'
    $f = Get-ChildItem -LiteralPath $d -Filter '*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $f) { Write-MSLine '  No run log yet.' 'dim'; return }
    Out-MSAnsi ''
    Write-MSLine ('  ' + $f.Name + '   (last ' + $lines + ' lines)') 'dim'
    foreach ($l in (Get-Content -LiteralPath $f.FullName -Encoding UTF8 -Tail $lines)) { Write-MSLine ('  ' + $l) 'label' }
    Out-MSAnsi ''
}
function Get-MSFolderSize([string]$p) {     # robocopy lists long paths too; nothing is copied
    if (-not (Test-Path -LiteralPath $p)) { return @(0, 0) }
    $o = @(robocopy $p 'NUL' /L /E /NFL /NDL /NJH /BYTES /NP /R:0 /W:0 2>&1 | ForEach-Object { [string]$_ })
    $nf = 0; $nb = 0
    foreach ($l in $o) {
        if ($l -match '^\s*Files :\s+(\d+)') { $nf = [long]$Matches[1] }
        if ($l -match '^\s*Bytes :\s+(\d+)') { $nb = [long]$Matches[1] }
    }
    return @($nf, $nb)
}
function space {
    $p = Get-MSPaths
    $di = New-Object System.IO.DriveInfo($p.Root.Substring(0, 1))
    $a = Get-MSFolderSize $p.Mirror; $b = Get-MSFolderSize $p.Archive
    Out-MSAnsi ''
    Write-MSLine ('  Drive     ' + [math]::Round($di.TotalSize / 1GB, 1) + ' GB total, ' + [math]::Round($di.AvailableFreeSpace / 1GB, 1) + ' GB free') 'value'
    Write-MSLine ('  Mirror    ' + $a[0] + ' files, ' + [math]::Round($a[1] / 1GB, 2) + ' GB') 'value'
    Write-MSLine ('  Archive   ' + $b[0] + ' files, ' + [math]::Round($b[1] / 1GB, 2) + ' GB') 'value'
    Out-MSAnsi ''
}
function source {
    param([switch]$Pin)
    if ($Pin) { sync -PinServer; return }
    $p = Get-MSPaths; $cfg = Get-MSConfig
    $idf = Join-Path (Get-MSDataDir) 'source-server.txt'
    $saved = '(none recorded)'; if (Test-Path -LiteralPath $idf) { $saved = ((Get-Content -LiteralPath $idf -Encoding UTF8 | Select-Object -First 1) + '').Trim() }
    $cur = $null; if ($p.Source) { try { $cur = Get-MSServerId $p.Source } catch { } }
    if (-not $cur) { $cur = '(not a network location, or not connected)' }
    $r = $null; if ($p.Source) { $r = Test-MSPathReachable $p.Source }
    $reach = 'not set'; $rc = 'warn'
    if ($r -eq $true) { $reach = 'reachable'; $rc = 'good' } elseif ($r -eq $false) { $reach = 'not reachable'; $rc = 'bad' } elseif ($p.Source) { $reach = 'not answering'; $rc = 'warn' }
    Out-MSAnsi ''
    Write-MSLine ('  Source folder     ' + $p.Source) 'value'
    Out-MSAnsi (Format-MSRow @((Seg '  Reachable         ' 'label'), (Seg $reach $rc)))
    Write-MSLine ('  Server behind it  ' + $cur) 'value'
    Write-MSLine ('  Recorded server   ' + $saved + '     (pinning is ' + $(if ($cfg.source.pinServer) { 'on' } else { 'off' }) + ')') 'value'
    Write-MSLine '  source -Pin       records the server behind the source as the one to trust' 'dim'
    Out-MSAnsi ''
}
function Set-MSVisibility([bool]$hide) {
    $p = Get-MSPaths; $n = 0
    foreach ($x in @($p.Archive, (Get-MSDataDir))) {
        if (Test-Path -LiteralPath $x) {
            $a = [IO.File]::GetAttributes($x)
            if ($hide) { [IO.File]::SetAttributes($x, ($a -bor [IO.FileAttributes]::Hidden)) } else { [IO.File]::SetAttributes($x, ($a -band (-bnot [IO.FileAttributes]::Hidden))) }
            $n++
        }
    }
    return $n
}
function hide   { $n = Set-MSVisibility $true;  Write-MSLine ('  Hid ' + $n + ' folder(s): the archive and the settings.') 'good' }
function unhide { $n = Set-MSVisibility $false; Write-MSLine ('  Un-hid ' + $n + ' folder(s). Type  hide  when you are done.') 'warn' }
function eject {
    $drv = (Get-MSPaths).Root.Substring(0, 2)
    Set-Location -LiteralPath $env:USERPROFILE
    try {
        $sh = New-Object -ComObject Shell.Application
        $sh.Namespace(17).ParseName($drv).InvokeVerb('Eject')
        Write-MSLine ('  Eject requested for ' + $drv + '. Wait for the Windows message, then pull the stick out.') 'good'
        Write-MSLine '  (If Windows says the device is in use, close this console and eject again.)' 'dim'
    } catch { Write-MSLine ('  Could not eject: ' + $_.Exception.Message) 'bad' }
}
function check {
    Out-MSAnsi ''
    $p = Get-MSPaths; $cfg = Get-MSConfig
    $items = @()
    $items += , @('settings file present', (Test-MSConfigExists))
    $items += , @('source folder set', [bool]$p.Source)
    $items += , @('7-Zip found', [bool](Get-MSSevenZip))
    $items += , @('archive folder present', (Test-Path -LiteralPath $p.Archive))
    $items += , @('no interrupted sync', -not (Test-Path -LiteralPath (Join-Path $p.Archive 'run-in-progress.txt')))
    if ($p.Source) { $items += , @('source reachable', ((Test-MSPathReachable $p.Source) -eq $true)) }
    if ($cfg.guard.enabled) { $items += , @('this machine is registered', (Test-MSMachineTrusted)) }
    foreach ($i in $items) { if ($i[1]) { Out-MSAnsi (Format-MSRow @((Seg '  OK    ' 'good'), (Seg $i[0] 'value'))) } else { Out-MSAnsi (Format-MSRow @((Seg '  --    ' 'warn'), (Seg $i[0] 'label'))) } }
    if ($cfg.guard.enabled) { $v = @(Get-Content -LiteralPath (Get-MSVisitFile) -ErrorAction SilentlyContinue | Where-Object { $_ }).Count; $vc = 'good'; if ($v -gt 0) { $vc = 'bad' }; Out-MSAnsi (Format-MSRow @((Seg '  refused visits recorded: ' 'label'), (Seg ([string]$v) $vc))) }
    Out-MSAnsi ''
}
function diag {
    $t = Get-MSTerminal
    $mode = 'blocks'; if ($t.Sixel) { $mode = 'image (Sixel)' }
    Write-MSLine ('  logo mode: ' + $mode + '   (' + $t.Why + ')') 'label'
    Write-MSLine ('  PowerShell ' + $PSVersionTable.PSVersion + '   config ' + (Get-MSConfigPath)) 'dim'
}

# ---- the optional guard commands
function machines {
    if (-not (Test-MSGuardEnabled)) { Write-MSLine '  The machine guard is off (turn it on in  setup).' 'dim'; return }
    $me = Get-MSMachine
    Out-MSAnsi ''
    $list = @(Get-MSTrusted)
    if ($list.Count -eq 0) { Write-MSLine '  No machine is registered yet. On each PC you trust run  MirrorStick-trust.cmd' 'warn' }
    $k = 0
    foreach ($t in $list) {
        $k++; $here = ''; if ($t.id -eq $me.Id) { $here = '   <- this machine' }
        Out-MSAnsi (Format-MSRow @((Seg ('  ' + $k).PadRight(5) 'dim'), (Seg ([string]$t.name).PadRight(22) 'value'), (Seg ([string]$t.user).PadRight(28) 'label'), (Seg ('added ' + $t.added) 'dim'), (Seg $here 'good')))
    }
    if ($list.Count -gt 0) { Write-MSLine '  untrust N  removes machine N' 'dim' }
    Out-MSAnsi ''
}
function trust {
    & (Get-MSPs) -NoProfile -ExecutionPolicy Bypass -Command ('. "' + (Join-Path $script:MSSrcDir 'console.ps1') + '" -Trust')
}
function untrust {
    param([int]$n = 0, [string]$Passphrase = '', [switch]$Force)
    $list = @(Get-MSTrusted)
    if ($n -lt 1 -or $n -gt $list.Count) { Write-MSLine '  Usage: untrust N      (N is the number shown by  machines)' 'label'; return }
    $v = $list[$n - 1]; $me = Get-MSMachine
    if ($v.id -eq $me.Id -and -not $Force) {
        Write-MSLine '  That is THIS machine. After removing it the console will not open here any more.' 'warn'
        Write-MSLine ('  If you really want that, run:  untrust ' + $n + ' -Force') 'label'; return
    }
    if (-not (Confirm-MSPassphrase $Passphrase 'untrust')) { Write-MSLine '  Wrong passphrase. Nothing changed.' 'bad'; return }
    Remove-MSTrusted $v.id
    Write-MSLine ('  Removed: ' + $v.name + '   (' + $v.user + ')') 'good'
}
function visitors {
    param([int]$n = 0)
    $f = Get-MSVisitFile
    if (-not (Test-Path -LiteralPath $f)) { Out-MSAnsi ''; Write-MSLine '  No visits recorded.' 'good'; Out-MSAnsi ''; return }
    $rows = @(Get-Content -LiteralPath $f -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json })
    [array]::Reverse($rows)
    Out-MSAnsi ''
    if ($n -gt 0 -and $n -le $rows.Count) {
        $r = $rows[$n - 1]
        Write-MSLine ('  Visit ' + $n + ' of ' + $rows.Count + '   (newest first)') 'bad'
        foreach ($p in $r.PSObject.Properties) { Out-MSAnsi (Format-MSRow @((Seg ('  ' + $p.Name).PadRight(16) 'label'), (Seg ((@($p.Value) -join ', ')) 'value'))) }
    } else {
        Write-MSLine ('  ' + $rows.Count + ' refused visit(s), newest first.   visitors N  shows everything about visit N') 'bad'
        Out-MSAnsi ''
        $k = 0
        foreach ($r in $rows) { $k++; Out-MSAnsi (Format-MSRow @((Seg ('  ' + $k).PadRight(5) 'dim'), (Seg ([string]$r.time).PadRight(21) 'value'), (Seg ([string]$r.computer).PadRight(20) 'accent'), (Seg ([string]$r.user).PadRight(26) 'value'), (Seg ([string]$r.reason) 'label'))) }
    }
    Out-MSAnsi ''
}
function clearvisits {
    param([string]$Passphrase = '')
    $f = Get-MSVisitFile
    if (-not (Test-Path -LiteralPath $f)) { Write-MSLine '  There are no visit records.' 'label'; return }
    if (-not (Confirm-MSPassphrase $Passphrase 'clearvisits')) { Write-MSLine '  Wrong passphrase. Nothing changed.' 'bad'; return }
    $cnt = @(Get-Content -LiteralPath $f -Encoding UTF8 | Where-Object { $_.Trim() }).Count
    [IO.File]::SetAttributes($f, [IO.FileAttributes]::Normal); Remove-Item -LiteralPath $f -Force
    Write-MSLine ('  Cleared ' + $cnt + ' visit record(s).') 'good'
}
function me {
    $info = Get-MSMachineInfo
    Out-MSAnsi ''
    if (Test-MSGuardEnabled) { if (Test-MSMachineTrusted) { Write-MSLine '  This machine is registered.' 'good' } else { Write-MSLine '  This machine is NOT registered.' 'bad' } } else { Write-MSLine '  (the machine guard is off)' 'dim' }
    Out-MSAnsi ''
    foreach ($k in $info.Keys) { Out-MSAnsi (Format-MSRow @((Seg ('  ' + $k).PadRight(16) 'label'), (Seg ((@($info[$k]) -join ', ')) 'value'))) }
    Out-MSAnsi ''
}

function help {
    Out-MSAnsi ''
    $rows = @(
        @('sync', 'copy the source folder into the mirror (new and changed files; old versions are archived)'),
        @('sync -Dry / plan', 'show what a sync would do, change nothing'),
        @('status', 'banner with the current state'),
        @('source', 'the source folder, whether it answers, the recorded server   (source -Pin records it)'),
        @('zips', 'the archive: one zip per run, newest first'),
        @('ziplist N [text]', 'what is inside zip N, optionally only paths containing text'),
        @('extract N text', 'restore files whose path contains text from zip N into _RESTORED'),
        @('log [N]', 'the last N lines (default 40) of the latest run log'),
        @('space', 'free space and the size of the mirror and the archive'),
        @('files / archive', 'open the mirror folder / the archive folder'),
        @('theme [id] / b', 'list themes, switch and remember one / next theme (or press B on an empty line)'),
        @('plugins', 'list plugins;  plugins enable <id>  /  plugins disable <id>'),
        @('setup / config', 'run the questions again / show or change a setting'),
        @('check / diag / version', 'health check / how the logo is drawn / version'),
        @('hide / unhide', 'hide or show the archive and settings folders'),
        @('eject', 'safely remove the stick'),
        @('machines / trust / untrust N', 'the machine guard: registered PCs (guard on)'),
        @('visitors [N] / clearvisits / me', 'the machine guard: refused visits, this PC''s details')
    )
    foreach ($r in $rows) { Out-MSAnsi (Format-MSRow @((Seg ('  ' + $r[0]).PadRight(34) 'accent'), (Seg $r[1] 'label'))) }
    if ($script:MSPluginCommands.Count -gt 0) {
        Out-MSAnsi ''; Write-MSLine '  from plugins' 'dim'
        foreach ($k in $script:MSPluginCommands.Keys) { Out-MSAnsi (Format-MSRow @((Seg ('  ' + $k).PadRight(34) 'accent'), (Seg $script:MSPluginCommands[$k] 'label'))) }
    }
    if ($script:MSUserCommands.Count -gt 0) {
        Out-MSAnsi ''; Write-MSLine '  your commands (commands folder)' 'dim'
        foreach ($k in $script:MSUserCommands.Keys) { Out-MSAnsi (Format-MSRow @((Seg ('  ' + $k).PadRight(34) 'accent'), (Seg $script:MSUserCommands[$k] 'label'))) }
    }
    Out-MSAnsi ''
}
function prompt {
    [Console]::Out.Write((Get-MSFg 'accent') + (Get-MSConfig).appName + '> ' + $script:MSReset)
    return ' '
}

# ------------------------------------------------------------------ start
if ($Test) {
    $all = @(Get-MSThemes)
    for ($i = 0; $i -lt $all.Count; $i++) { [void](Use-MSTheme $all[$i].Id); Show-MSBanner; Out-MSAnsi '=====' }
    return
}
try { $Host.UI.RawUI.WindowTitle = [string](Get-MSConfig).appName } catch { }
try {
    $raw = $Host.UI.RawUI; $bs = $raw.BufferSize
    if ($bs.Width -lt 120) { $bs.Width = 120 }; if ($bs.Height -lt 3000) { $bs.Height = 3000 }; $raw.BufferSize = $bs
    $ws = $raw.WindowSize; $ws.Width = 120; $ws.Height = [Math]::Min(42, $raw.MaxWindowSize.Height); $raw.WindowSize = $ws
} catch { }
$startRoot = (Get-MSPaths).Root
if (Test-Path -LiteralPath $startRoot) { Set-Location -LiteralPath $startRoot }
# press B on an empty line = next theme (falls back to typing  b  if the keyboard hook is not available)
try {
    $handler = {
        param($key, $arg)
        $line = $null; $cursor = $null
        [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
        if ($line.Length -eq 0) {
            [Microsoft.PowerShell.PSConsoleReadLine]::Insert('banner')
            [Microsoft.PowerShell.PSConsoleReadLine]::AcceptLine()
        } else { [Microsoft.PowerShell.PSConsoleReadLine]::Insert($key.KeyChar) }
    }
    Set-PSReadLineKeyHandler -Chord 'b' -BriefDescription NextTheme -ScriptBlock $handler
    Set-PSReadLineKeyHandler -Chord 'B' -BriefDescription NextTheme -ScriptBlock $handler
    Set-PSReadLineOption -HistorySaveStyle SaveNothing
} catch { }
Show-MSBanner
Invoke-MSHook 'ConsoleStart' @{ }
