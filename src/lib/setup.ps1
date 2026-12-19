# setup.ps1 - the first-run questions. Everything personal (names, paths, logo, password, guard) is asked here and
# saved in config\mirrorstick.json, which is never part of the repository.
#   Invoke-MSSetup                    asks the questions
#   Invoke-MSSetup -Answers @{...}    no questions: any key you leave out keeps its default (used by the tests and by scripts)
# Answer keys: appName companyName tagline sourcePath storageRoot copyFolder archiveFolder encrypt passwordMode password
#              logoEnabled logoFile logoDarkToLight theme guardEnabled guardPassphrase recordVisits guardTitle guardMessage
#              visitFields pinServer requireNetworkDrive install7zip

function Read-MSAnswer {
    param([string]$Prompt, [string]$Default = '')
    $suffix = ''; if ($Default) { $suffix = ' [' + $Default + ']' }
    $a = Read-Host ($Prompt + $suffix)
    if ([string]::IsNullOrWhiteSpace($a)) { return $Default }
    return $a.Trim().Trim('"')
}
function Read-MSYesNo {
    param([string]$Prompt, [bool]$Default)
    $hint = 'y/N'; if ($Default) { $hint = 'Y/n' }
    while ($true) {
        $a = Read-Host ($Prompt + ' [' + $hint + ']')
        if ([string]::IsNullOrWhiteSpace($a)) { return $Default }
        if ($a -match '^(y|yes)$') { return $true }
        if ($a -match '^(n|no)$') { return $false }
    }
}
function Read-MSSecret([string]$Prompt) {
    $sec = Read-Host $Prompt -AsSecureString
    return [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
}
function Test-MSFolderName([string]$name) {
    if ([string]::IsNullOrWhiteSpace($name)) { return $false }
    if ($name.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) { return $false }
    return ($name -ne '.' -and $name -ne '..')
}
function Get-MSAnswerValue($Answers, [string]$key, $default) {
    if ($Answers -and $Answers.ContainsKey($key) -and $null -ne $Answers[$key]) { return $Answers[$key] }
    return $default
}

function Invoke-MSSetup {
    param($Answers = $null, [switch]$Quiet)
    $interactive = ($null -eq $Answers)
    $cfg = Get-MSDefaultConfig
    if (Test-MSConfigExists) { $cfg = Get-MSConfig -Reload }       # running setup again starts from the current values
    $say = { param($t, $c) if (-not $Quiet) { Write-MSLine $t $c } }

    if ($interactive) {
        & $say '' 'white'
        & $say '  MirrorStick setup' 'accent'
        & $say '  Press Enter to accept the value in [brackets]. Nothing leaves this PC.' 'dim'
        & $say '' 'white'
    }

    # 1. names
    $cfg.appName = [string](Get-MSAnswerValue $Answers 'appName' $(if ($interactive) { Read-MSAnswer 'Name shown in the banner' $cfg.appName } else { $cfg.appName }))
    $cfg.companyName = [string](Get-MSAnswerValue $Answers 'companyName' $(if ($interactive) { Read-MSAnswer 'Your company or organisation, shown in the banner (empty = none)' $cfg.companyName } else { $cfg.companyName }))
    $cfg.tagline = [string](Get-MSAnswerValue $Answers 'tagline' $cfg.tagline)

    # 2. the source folder
    $src = [string](Get-MSAnswerValue $Answers 'sourcePath' $(if ($interactive) { Read-MSAnswer 'Folder to mirror (the source; it is only ever read)' $cfg.source.path } else { $cfg.source.path }))
    $src = $src.Trim().Trim('"')
    if ($interactive -and $src -and -not (Test-Path -LiteralPath $src -PathType Container)) {
        Write-MSLine ('  That folder does not exist right now: ' + $src) 'warn'
        if (-not (Read-MSYesNo '  Keep it anyway (for example a network drive that is not connected)?' $true)) { $src = '' }
    }
    $cfg.source.path = $src
    $cfg.source.requireNetworkDrive = [bool](Get-MSAnswerValue $Answers 'requireNetworkDrive' $cfg.source.requireNetworkDrive)
    $cfg.source.pinServer = [bool](Get-MSAnswerValue $Answers 'pinServer' $(if ($interactive) { Read-MSYesNo '  Remember which network server the source belongs to, and refuse any other? (for network drives)' $cfg.source.pinServer } else { $cfg.source.pinServer }))

    # 3. where the copy and the archive live
    $defRoot = Split-Path -Parent (Get-MSRoot)
    $root = [string](Get-MSAnswerValue $Answers 'storageRoot' $(if ($interactive) { Read-MSAnswer 'Folder that holds the copy and the archive' $(if ($cfg.storage.root) { $cfg.storage.root } else { $defRoot }) } else { $cfg.storage.root }))
    $cfg.storage.root = $root.Trim().Trim('"')
    foreach ($pair in @(@('copyFolder', 'Name of the copy folder', 'copyFolder'), @('archiveFolder', 'Name of the archive folder', 'archiveFolder'))) {
        $cur = [string]$cfg.storage[$pair[2]]
        $v = [string](Get-MSAnswerValue $Answers $pair[0] $(if ($interactive) { Read-MSAnswer $pair[1] $cur } else { $cur }))
        if (-not (Test-MSFolderName $v)) { Write-MSLine ('  "' + $v + '" is not a valid folder name, keeping "' + $cur + '".') 'warn'; $v = $cur }
        $cfg.storage[$pair[2]] = $v
    }
    if ($cfg.storage.copyFolder -eq $cfg.storage.archiveFolder) { $cfg.storage.archiveFolder = $cfg.storage.archiveFolder + '_archive' }

    # 4. archive encryption
    $cfg.archive.encrypt = [bool](Get-MSAnswerValue $Answers 'encrypt' $(if ($interactive) { Read-MSYesNo 'Encrypt the archive zips with a password (AES-256)?' $cfg.archive.encrypt } else { $cfg.archive.encrypt }))
    if ($cfg.archive.encrypt) {
        $mode = [string](Get-MSAnswerValue $Answers 'passwordMode' '')
        if (-not $mode -and $interactive) {
            Write-MSLine '  How should MirrorStick get the password?' 'white'
            Write-MSLine '    1  ask me every time (default, never stored)' 'label'
            Write-MSLine '    2  store it in the config file (plain text on this PC)' 'label'
            Write-MSLine '    3  read it from the environment variable MIRRORSTICK_PASSWORD' 'label'
            $m = Read-MSAnswer '  Choose' '1'
            $mode = @{ '1' = 'prompt'; '2' = 'config'; '3' = 'env' }[$m]; if (-not $mode) { $mode = 'prompt' }
        }
        if (-not $mode) { $mode = $cfg.archive.passwordMode }
        $cfg.archive.passwordMode = $mode
        if ($mode -eq 'config') {
            $pw = [string](Get-MSAnswerValue $Answers 'password' '')
            if (-not $pw -and $interactive) { $pw = Read-MSSecret '  Password' }
            $cfg.archive.password = $pw
        } else { $cfg.archive.password = '' }
    }

    # 5. logo
    $cfg.logo.enabled = [bool](Get-MSAnswerValue $Answers 'logoEnabled' $(if ($interactive) { Read-MSYesNo 'Show your own logo in the console? (a PNG file)' $cfg.logo.enabled } else { $cfg.logo.enabled }))
    if ($cfg.logo.enabled) {
        $lf = [string](Get-MSAnswerValue $Answers 'logoFile' $(if ($interactive) { Read-MSAnswer '  Path of the logo PNG (transparent background looks best)' $cfg.logo.file } else { $cfg.logo.file }))
        $lf = $lf.Trim().Trim('"')
        if ($lf -and -not (Test-Path -LiteralPath $lf -PathType Leaf)) { Write-MSLine ('  File not found: ' + $lf + '   (logo switched off)') 'warn'; $lf = '' }
        $cfg.logo.file = $lf
        if (-not $lf) { $cfg.logo.enabled = $false }
        else { $cfg.logo.darkToLight = [bool](Get-MSAnswerValue $Answers 'logoDarkToLight' $(if ($interactive) { Read-MSYesNo '  Is the logo dark? Make its dark parts light so they show on a dark console?' $cfg.logo.darkToLight } else { $cfg.logo.darkToLight })) }
    }

    # 6. theme
    $themes = @(Get-MSThemes)
    $chosen = [string](Get-MSAnswerValue $Answers 'theme' '')
    if (-not $chosen -and $interactive -and $themes.Count -gt 0) {
        Write-MSLine '  Themes:' 'white'
        for ($i = 0; $i -lt $themes.Count; $i++) { Write-MSLine ('    ' + ($i + 1) + '  ' + $themes[$i].Name) 'label' }
        $n = Read-MSAnswer '  Choose a theme' '1'
        $idx = 0; if ([int]::TryParse($n, [ref]$idx) -and $idx -ge 1 -and $idx -le $themes.Count) { $chosen = $themes[$idx - 1].Id }
    }
    if ($chosen -and ($themes | Where-Object { $_.Id -eq $chosen })) { $cfg.theme = $chosen }

    # 7. the machine guard (off by default)
    $cfg.guard.enabled = [bool](Get-MSAnswerValue $Answers 'guardEnabled' $(if ($interactive) {
        Write-MSLine '' 'white'
        Write-MSLine '  Machine guard (optional): only PCs you register can run MirrorStick; any other PC gets a STOP screen.' 'white'
        Write-MSLine '  It is a deterrent, not real security. You can also have it record the visit (computer name, user, ...).' 'dim'
        Read-MSYesNo '  Turn the machine guard on?' $false } else { $cfg.guard.enabled }))
    $guardPass = ''
    if ($cfg.guard.enabled) {
        $cfg.guard.recordVisits = [bool](Get-MSAnswerValue $Answers 'recordVisits' $(if ($interactive) {
            Write-MSLine '  Recording a visit stores details about the OTHER person''s PC on your stick. Check your local privacy rules first.' 'warn'
            Read-MSYesNo '  Record refused visits?' $false } else { $cfg.guard.recordVisits }))
        $cfg.guard.title = [string](Get-MSAnswerValue $Answers 'guardTitle' $(if ($interactive) { Read-MSAnswer '  Big word on the STOP screen' $cfg.guard.title } else { $cfg.guard.title }))
        $cfg.guard.message = [string](Get-MSAnswerValue $Answers 'guardMessage' $(if ($interactive) { Read-MSAnswer '  Message under it' $cfg.guard.message } else { $cfg.guard.message }))
        $vf = Get-MSAnswerValue $Answers 'visitFields' $null
        if ($null -ne $vf) { $cfg.guard.visitFields = @($vf) }
        $guardPass = [string](Get-MSAnswerValue $Answers 'guardPassphrase' '')
        if (-not $guardPass -and $interactive) {
            while ($true) {
                $p1 = Read-MSSecret '  Choose a passphrase (needed to register machines and to change guard settings)'
                $p2 = Read-MSSecret '  Again'
                if ($p1 -and $p1 -ceq $p2) { $guardPass = $p1; break }
                Write-MSLine '  The two entries differ or are empty. Try again.' 'warn'
            }
        }
    }

    # save
    Save-MSConfig $cfg
    if ($cfg.guard.enabled -and $guardPass) { Set-MSGuardPassphrase $guardPass }

    # 7-Zip
    $want7 = [bool](Get-MSAnswerValue $Answers 'install7zip' $false)
    if (-not (Get-MSSevenZip)) {
        if ($interactive) { $want7 = Read-MSYesNo '7-Zip is needed to write the archive zips and was not found. Download it now (official release, checked against a pinned hash)?' $true }
        if ($want7) { try { & (Join-Path (Join-Path (Get-MSRoot) 'tools') 'Install-7zip.ps1') } catch { Write-MSLine ('  Could not install 7-Zip: ' + $_.Exception.Message) 'bad' } }
        elseif ($interactive) { Write-MSLine '  Without 7-Zip the first sync works, but archiving replaced files will stop. Run tools\Install-7zip.ps1 later.' 'warn' }
    }

    if ($interactive) {
        Write-MSLine '' 'white'
        Write-MSLine ('  Saved: ' + (Get-MSConfigPath)) 'good'
        Write-MSLine '  Type  help  for the commands, or  setup  to run this again.' 'dim'
        Write-MSLine '' 'white'
    }
    return (Get-MSConfig -Reload)
}

# the config with secrets hidden, for the console command  config
function Get-MSConfigDisplay {
    $cfg = Get-MSConfig
    $copy = ConvertTo-MSHashtable ($cfg | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
    if ($copy.archive.password) { $copy.archive.password = '********' }
    if ($copy.guard.passphraseHash) { $copy.guard.passphraseHash = '(set)' }
    if ($copy.guard.passphraseSalt) { $copy.guard.passphraseSalt = '(set)' }
    return $copy
}

# console command  config <dotted.key> <value>
function Set-MSConfigValue {
    param([string]$Key, [string]$Value)
    $blocked = 'guard.passphraseHash', 'guard.passphraseSalt', 'version'
    if ($blocked -contains $Key) { throw ('"' + $Key + '" cannot be changed this way.') }
    $cfg = Get-MSConfig
    $parts = $Key.Split('.'); $node = $cfg
    for ($i = 0; $i -lt $parts.Count - 1; $i++) {
        if (-not ($node -is [System.Collections.IDictionary]) -or -not $node.Contains($parts[$i])) { throw ('Unknown setting: ' + $Key) }
        $node = $node[$parts[$i]]
    }
    $leaf = $parts[$parts.Count - 1]
    if (-not ($node -is [System.Collections.IDictionary]) -or -not $node.Contains($leaf)) { throw ('Unknown setting: ' + $Key) }
    $cur = $node[$leaf]
    if ($cur -is [bool]) { if ($Value -match '^(true|1|yes|on)$') { $node[$leaf] = $true } elseif ($Value -match '^(false|0|no|off)$') { $node[$leaf] = $false } else { throw 'Use true or false.' } }
    elseif ($cur -is [int] -or $cur -is [long]) { $n = 0; if (-not [int]::TryParse($Value, [ref]$n)) { throw 'Use a whole number.' }; $node[$leaf] = $n }
    elseif ($cur -is [System.Collections.IEnumerable] -and -not ($cur -is [string])) { $node[$leaf] = @($Value.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
    else { $node[$leaf] = $Value }
    Save-MSConfig $cfg
}