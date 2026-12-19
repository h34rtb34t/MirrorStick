# guard.ps1 - the optional machine guard (off by default).
# When it is on, only registered machines can open the console or run a sync. A machine that is not registered gets a
# big STOP screen and, if you chose that, a record of the visit. It is a deterrent, not a lock: the files on the stick
# are plain files, and the scripts are readable by whoever holds it.

function Get-MSTrustFile  { return (Join-Path (Get-MSDataDir) 'trusted.json') }
function Get-MSVisitFile  { return (Join-Path (Get-MSDataDir) 'visits.jsonl') }
function Test-MSGuardEnabled { return [bool](Get-MSConfig).guard.enabled }

function Get-MSMachine {
    $cn = $env:COMPUTERNAME; $guid = ''
    if ($env:MIRRORSTICK_FAKE_MACHINE) { $cn = $env:MIRRORSTICK_FAKE_MACHINE; $guid = 'fake-' + $env:MIRRORSTICK_FAKE_MACHINE }   # tests: pretend to be another machine
    else { try { $guid = [string](Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid -ErrorAction Stop).MachineGuid } catch { } }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes(($guid + '|' + $cn).ToLowerInvariant()))
    return @{ Id = (($bytes | ForEach-Object { $_.ToString('x2') }) -join ''); Name = $cn }
}

function Get-MSTrusted {
    $f = Get-MSTrustFile
    if (-not (Test-Path -LiteralPath $f)) { return @() }
    try { return @((Get-Content -LiteralPath $f -Raw -Encoding UTF8) | ConvertFrom-Json) } catch { return @() }
}
function Test-MSMachineTrusted {
    $me = Get-MSMachine
    foreach ($t in (Get-MSTrusted)) { if ($t.id -eq $me.Id) { return $true } }
    return $false
}
function Add-MSTrusted {
    $me = Get-MSMachine
    $list = @(Get-MSTrusted | Where-Object { $_.id -ne $me.Id })
    $list += [pscustomobject]@{ id = $me.Id; name = $me.Name; user = ($env:USERDOMAIN + '\' + $env:USERNAME); added = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') }
    Write-MSHiddenText (Get-MSTrustFile) (ConvertTo-Json -InputObject @($list) -Depth 4) $false
    return $me
}
function Remove-MSTrusted([string]$id) {
    $list = @(Get-MSTrusted | Where-Object { $_.id -ne $id })
    $json = '[]'
    if ($list.Count -gt 0) { $json = ConvertTo-Json -InputObject @($list) -Depth 4 }
    Write-MSHiddenText (Get-MSTrustFile) $json $false
}

# ------------------------------------------------------------------ passphrase (stored only as a salted hash)
function Get-MSPassphraseHash([string]$plain, [string]$salt) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    return [Convert]::ToBase64String($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($salt + '|' + $plain)))
}
function Set-MSGuardPassphrase([string]$plain) {
    $cfg = Get-MSConfig
    $saltBytes = New-Object byte[] 16
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create(); $rng.GetBytes($saltBytes)
    $salt = [Convert]::ToBase64String($saltBytes)
    $cfg.guard.passphraseSalt = $salt
    $cfg.guard.passphraseHash = Get-MSPassphraseHash $plain $salt
    Save-MSConfig $cfg
}
function Test-MSGuardPassphrase([string]$plain) {
    $g = (Get-MSConfig).guard
    if (-not $g.passphraseHash) { return $false }
    return ((Get-MSPassphraseHash $plain ([string]$g.passphraseSalt)) -ceq [string]$g.passphraseHash)
}
function Confirm-MSPassphrase {
    param([string]$Given = '', [string]$What = 'action')
    $pp = $Given
    if (-not $pp) {
        $sec = Read-Host 'Passphrase' -AsSecureString
        $pp = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
    }
    if (Test-MSGuardPassphrase $pp) { return $true }
    Write-MSVisit ('wrong passphrase: ' + $What)
    return $false
}

# ------------------------------------------------------------------ what a visit records (only the fields you chose)
function Get-MSMachineInfo {
    $all = [ordered]@{}
    $me = Get-MSMachine
    $all.time = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    $all.computer = $me.Name
    $all.user = ($env:USERDOMAIN + '\' + $env:USERNAME)
    $all.domain = $env:USERDNSDOMAIN
    $all.psVersion = [string]$PSVersionTable.PSVersion
    try { $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop; $all.os = ($os.Caption + ' ' + $os.Version) } catch { }
    try { $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop; $all.maker = $cs.Manufacturer; $all.model = $cs.Model; $all.ramGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1) } catch { }
    try { $all.biosSerial = [string](Get-CimInstance Win32_BIOS -ErrorAction Stop).SerialNumber } catch { }
    try {
        $nics = @(Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True' -ErrorAction Stop)
        $all.ip = @($nics | ForEach-Object { $_.IPAddress } | Where-Object { $_ -and $_ -notmatch ':' })
        $all.mac = @($nics | ForEach-Object { $_.MACAddress } | Where-Object { $_ })
        $all.gateway = @($nics | ForEach-Object { $_.DefaultIPGateway } | Where-Object { $_ })
    } catch { }
    try { $all.mappedDrives = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=4' -ErrorAction Stop | ForEach-Object { $_.DeviceID + ' ' + $_.ProviderName }) } catch { }
    try {
        $root = (Get-MSPaths).Root
        $ld = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='" + $root.Substring(0, 2) + "'") -ErrorAction Stop
        $all.drive = ($ld.DeviceID + ' ' + $ld.VolumeName + ' serial ' + $ld.VolumeSerialNumber)
    } catch { }
    try {
        $p = Get-CimInstance Win32_Process -Filter ('ProcessId=' + $PID) -ErrorAction Stop
        $pp = Get-CimInstance Win32_Process -Filter ('ProcessId=' + $p.ParentProcessId) -ErrorAction SilentlyContinue
        if ($pp) { $all.startedBy = $pp.Name }
    } catch { }
    return $all
}
function Write-MSVisit([string]$reason) {
    try {
        $g = (Get-MSConfig).guard
        if (-not ($g.enabled -and $g.recordVisits)) { return }
        $all = Get-MSMachineInfo
        $all.reason = $reason
        $keep = [ordered]@{}
        foreach ($k in $all.Keys) { if (($k -eq 'reason') -or ($k -eq 'time') -or (@($g.visitFields) -contains $k)) { $keep[$k] = $all[$k] } }
        Write-MSHiddenText (Get-MSVisitFile) ((ConvertTo-Json -InputObject $keep -Compress -Depth 4) + [Environment]::NewLine) $true
    } catch { }
}

# ------------------------------------------------------------------ the big STOP screen
$script:MSGlyphs = @{
    'A' = '.###.', '#...#', '#####', '#...#', '#...#'; 'B' = '####.', '#...#', '####.', '#...#', '####.'
    'C' = '.####', '#....', '#....', '#....', '.####'; 'D' = '####.', '#...#', '#...#', '#...#', '####.'
    'E' = '#####', '#....', '####.', '#....', '#####'; 'F' = '#####', '#....', '####.', '#....', '#....'
    'G' = '.####', '#....', '#..##', '#...#', '.###.'; 'H' = '#...#', '#...#', '#####', '#...#', '#...#'
    'I' = '#####', '..#..', '..#..', '..#..', '#####'; 'J' = '..###', '...#.', '...#.', '#..#.', '.##..'
    'K' = '#...#', '#..#.', '###..', '#..#.', '#...#'; 'L' = '#....', '#....', '#....', '#....', '#####'
    'M' = '#...#', '##.##', '#.#.#', '#...#', '#...#'; 'N' = '#...#', '##..#', '#.#.#', '#..##', '#...#'
    'O' = '.###.', '#...#', '#...#', '#...#', '.###.'; 'P' = '####.', '#...#', '####.', '#....', '#....'
    'Q' = '.###.', '#...#', '#.#.#', '#..#.', '.##.#'; 'R' = '####.', '#...#', '####.', '#..#.', '#...#'
    'S' = '.####', '#....', '.###.', '....#', '####.'; 'T' = '#####', '..#..', '..#..', '..#..', '..#..'
    'U' = '#...#', '#...#', '#...#', '#...#', '.###.'; 'V' = '#...#', '#...#', '#...#', '.#.#.', '..#..'
    'W' = '#...#', '#...#', '#.#.#', '##.##', '#...#'; 'X' = '#...#', '.#.#.', '..#..', '.#.#.', '#...#'
    'Y' = '#...#', '.#.#.', '..#..', '..#..', '..#..'; 'Z' = '#####', '...#.', '..#..', '.#...', '#####'
    '0' = '.###.', '#..##', '#.#.#', '##..#', '.###.'; '1' = '..#..', '.##..', '..#..', '..#..', '.###.'
    '2' = '.###.', '#...#', '..##.', '.#...', '#####'; '3' = '####.', '....#', '.###.', '....#', '####.'
    '4' = '#..#.', '#..#.', '#####', '...#.', '...#.'; '5' = '#####', '#....', '####.', '....#', '####.'
    '6' = '.###.', '#....', '####.', '#...#', '.###.'; '7' = '#####', '....#', '...#.', '..#..', '..#..'
    '8' = '.###.', '#...#', '.###.', '#...#', '.###.'; '9' = '.###.', '#...#', '.####', '....#', '.###.'
    '!' = '..#..', '..#..', '..#..', '.....', '..#..'; '?' = '.###.', '#...#', '..##.', '.....', '..#..'
    '-' = '.....', '.....', '.###.', '.....', '.....'; '.' = '.....', '.....', '.....', '.....', '..#..'
    ' ' = '.....', '.....', '.....', '.....', '.....'
}
# the five text rows of a word in block letters; scaleX = columns per pixel
function Get-MSBlockRows([string]$text, [int]$scaleX = 2) {
    $block = [string][char]0x2588
    $rows = @('', '', '', '', '')
    foreach ($ch in $text.ToUpperInvariant().ToCharArray()) {
        $g = $script:MSGlyphs[[string]$ch]
        if (-not $g) { $g = $script:MSGlyphs['?'] }
        for ($r = 0; $r -lt 5; $r++) {
            $line = ''
            foreach ($c in $g[$r].ToCharArray()) { if ($c -eq '#') { $line += ($block * $scaleX) } else { $line += (' ' * $scaleX) } }
            $rows[$r] += $line + (' ' * $scaleX)
        }
    }
    return $rows
}
function Show-MSGuardStop {
    param([string]$Reason = 'machine not registered')
    $g = (Get-MSConfig).guard
    $title = [string]$g.title; if (-not $title) { $title = 'STOP' }
    $width = 80; try { $width = [Console]::WindowWidth } catch { }
    $maxChars = [math]::Max(1, [int](($width - 4) / 12)); if ($title.Length -gt $maxChars) { $title = $title.Substring(0, $maxChars) }
    Write-Host ''
    $rows = Get-MSBlockRows $title 2
    foreach ($r in $rows) { Write-Host ('   ' + $r) -ForegroundColor Red; Write-Host ('   ' + $r) -ForegroundColor Red }
    Write-Host ''
    $msg = [string]$g.message; if (-not $msg) { $msg = 'This machine is not registered.' }
    Write-Host ('  ' + $msg + '  ') -ForegroundColor White -BackgroundColor Red
    Write-Host ''
    Write-MSVisit $Reason
    if (Get-Command Invoke-MSHook -ErrorAction SilentlyContinue) { Invoke-MSHook 'GuardRefused' @{ Reason = $Reason } }
}
# the one check every entry point calls: true = carry on
function Assert-MSMachine {
    param([string]$Where = 'start')
    if (-not (Test-MSGuardEnabled)) { return $true }
    if (Test-MSMachineTrusted) { return $true }
    Show-MSGuardStop ('machine not registered (' + $Where + ')')
    return $false
}