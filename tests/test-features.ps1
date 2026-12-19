<#
  test-features.ps1 - setup, config, themes, logo, plugins, guard and the leak scanner.
  Usage: pwsh -File tests\test-features.ps1
#>
param([string]$WorkDir = '')
. (Join-Path $PSScriptRoot '_lib.ps1')
if (-not $WorkDir) { $WorkDir = Join-Path $PSScriptRoot '.work\features' }
foreach ($f in 'sevenzip', 'guard', 'plugins', 'status', 'themes', 'layouts', 'logo', 'setup') { . (Join-Path $script:Repo ('src\lib\' + $f + '.ps1')) }
$script:MSTest = $true
$F = New-Fake -Work $WorkDir
$logo = Join-Path $script:Repo 'assets\sample-logo.png'

function Cap([scriptblock]$sb) {      # run something and return what it printed to the console, without colour codes
    $sw = New-Object System.IO.StringWriter; $old = [Console]::Out; [Console]::SetOut($sw)
    try { & $sb *>&1 | Out-Null } finally { [Console]::SetOut($old) }
    $script:LastOut = ($sw.ToString() -replace "\x1b\[[0-9;]*m", '')
    return $script:LastOut
}
$ESC = [string][char]27

Write-Section '[1] setup, answered without questions'
$c = Invoke-MSSetup -Answers @{ appName = 'Acme Mirror'; companyName = 'Acme Ltd'; sourcePath = $F.Src; storageRoot = $F.Store; copyFolder = 'Copy'; archiveFolder = 'Old'; encrypt = $true; passwordMode = 'config'; password = ('p@ss' + '-word'); logoEnabled = $true; logoFile = $logo; logoDarkToLight = $true; theme = 'bar' } -Quiet
Assert-That (($c.appName -eq 'Acme Mirror') -and ($c.companyName -eq 'Acme Ltd')) 'names are saved'
Assert-That (($c.storage.copyFolder -eq 'Copy') -and ($c.storage.archiveFolder -eq 'Old') -and ($c.source.path -eq $F.Src)) 'folders are saved'
Assert-That (($c.archive.passwordMode -eq 'config') -and ($c.archive.password -eq 'p@ss-word')) 'a stored password is saved in the config (the user chose that)'
Assert-That (($c.logo.enabled) -and ($c.logo.file -eq $logo) -and $c.logo.darkToLight) 'the logo choice is saved'
Assert-That ($c.theme -eq 'bar') 'the theme is saved'
$c = Invoke-MSSetup -Answers @{ copyFolder = 'bad:name'; archiveFolder = 'bad:name'; logoEnabled = $true; logoFile = (Join-Path $F.Work 'missing.png'); theme = 'no-such-theme'; passwordMode = 'env' } -Quiet
Assert-That (($c.storage.copyFolder -eq 'Copy') -and ($c.storage.archiveFolder -eq 'Old')) 'invalid folder names are refused and the old values kept'
Assert-That ((-not $c.logo.enabled) -and ($c.theme -eq 'bar')) 'a missing logo file switches the logo off; an unknown theme is ignored'
Assert-That ($c.archive.password -eq '') 'switching the password mode to "env" clears the stored password'
$c = Invoke-MSSetup -Answers @{ copyFolder = 'Same'; archiveFolder = 'Same' } -Quiet
Assert-That ($c.storage.copyFolder -ne $c.storage.archiveFolder) 'the copy and archive folders can never share a name'
$c = Invoke-MSSetup -Answers @{ copyFolder = 'Mirror'; archiveFolder = '_archive'; appName = 'MirrorStick'; companyName = '' } -Quiet

Write-Section '[2] config commands'
Set-MSConfigValue 'safety.minPercent' '70'; Set-MSConfigValue 'sync.threads' '4'; Set-MSConfigValue 'logo.darkToLight' 'false'; Set-MSConfigValue 'guard.visitFields' 'time, computer ,user'
$c = Get-MSConfig -Reload
Assert-That (($c.safety.minPercent -eq 70) -and ($c.sync.threads -eq 4) -and ($c.logo.darkToLight -eq $false)) 'numbers and booleans are typed correctly'
Assert-That ((@($c.guard.visitFields) -join ',') -eq 'time,computer,user') 'a list is split on commas'
$threw = $false; try { Set-MSConfigValue 'no.such.key' 'x' } catch { $threw = $true }
Assert-That $threw 'an unknown setting is refused'
$threw = $false; try { Set-MSConfigValue 'guard.passphraseHash' 'x' } catch { $threw = $true }
Assert-That $threw 'the passphrase hash cannot be edited by hand'
$threw = $false; try { Set-MSConfigValue 'sync.threads' 'many' } catch { $threw = $true }
Assert-That $threw 'a wrong type is refused'
Set-MSConfigValue 'archive.password' 'topsecret'
$disp = Get-MSConfigDisplay
Assert-That ($disp.archive.password -eq '********') 'the displayed config hides the password'
Set-MSConfigValue 'archive.password' ''; Set-MSConfigValue 'safety.minPercent' '80'; Set-MSConfigValue 'sync.threads' '8'

Write-Section '[3] themes and banners'
$themes = @(Get-MSThemes)
Assert-That ($themes.Count -ge 6) ('the shipped themes are found (' + $themes.Count + ')')
Assert-That ((@($themes | Where-Object { $_.Layout -eq 'custom' -and $_.HasBanner }).Count) -ge 1) 'a custom-banner theme is among them'
foreach ($t in $themes) {
    [void](Use-MSTheme $t.Id)
    $o = Cap { Show-MSBanner }
    Assert-That (($o -match 'MirrorStick') -and ($o -match 'Source') -and ($o -match 'sync')) ('theme "' + $t.Id + '" renders the app name, status and commands')
}
[void](Use-MSTheme 'frame'); $first = (Get-MSCurrentTheme).Id
$next = (Switch-MSNextTheme).Id
Assert-That ($next -ne $first) 'Switch-MSNextTheme moves to another theme'
Set-MSConfigValue 'appName' 'Zebra Sync'; Set-MSConfigValue 'companyName' 'Zebra Inc'
[void](Use-MSTheme 'rule'); $o = Cap { Show-MSBanner }
Assert-That (($o -match 'Zebra Sync') -and ($o -match 'Zebra Inc')) 'the banner shows YOUR name and company, nothing hard-coded'
Set-MSConfigValue 'appName' 'MirrorStick'; Set-MSConfigValue 'companyName' ''
Assert-That ((Resolve-MSColor '#ff8800') -join ',' -eq '255,136,0') 'hex colours resolve'
Assert-That ((Resolve-MSColor '10,20,30') -join ',' -eq '10,20,30') 'r,g,b colours resolve'
Assert-That ((Resolve-MSColor 'accent') -join ',' -eq ((Resolve-MSColor $script:MSRoles['accent']) -join ',')) 'role names resolve through the theme'

Write-Section '[4] the logo'
Set-MSConfigValue 'logo.enabled' 'true'; Set-MSConfigValue 'logo.file' $logo
$s = Get-MSLogoText $logo 'sixel' 400 $false
Assert-That ($s.StartsWith($ESC + 'P0;1;0q') -and $s.EndsWith($ESC + [string][char]92)) 'the Sixel image has a valid start and end'
Assert-That ($s -match '"1;1;400;\d+') 'its raster size is the requested width'
Assert-That ($s.Length -gt 2000) 'and it carries image data'
$b = Get-MSLogoText $logo 'blocks' 60 $false
Assert-That (($b -match [regex]::Escape($ESC + '[38;2;')) -and (($b -split "`n").Count -gt 3)) 'the block version has colour codes and several rows'
Add-Type -AssemblyName System.Drawing
$darkPng = Join-Path $F.Work 'dark.png'
$bm = New-Object System.Drawing.Bitmap 40, 40; $gr = [System.Drawing.Graphics]::FromImage($bm); $gr.Clear([System.Drawing.Color]::Transparent)
$gr.FillRectangle([System.Drawing.Brushes]::Black, 4, 4, 32, 32); $gr.Dispose(); $bm.Save($darkPng, [System.Drawing.Imaging.ImageFormat]::Png); $bm.Dispose()
$d1 = Get-MSLogoText $darkPng 'blocks' 20 $false; $d2 = Get-MSLogoText $darkPng 'blocks' 20 $true
Assert-That ($d1 -ne $d2) 'darkToLight changes the picture'
Assert-That ((@(Get-ChildItem -LiteralPath (Join-Path (Get-MSDataDir) 'cache') -Filter 'logo-*.txt').Count) -ge 3) 'converted logos are cached'
$o = Cap { [void](Show-MSLogo) }
Assert-That ($o.Length -gt 100) 'Show-MSLogo draws it'
Set-MSConfigValue 'logo.file' (Join-Path $F.Work 'nope.png')
$drew = $true; $o = Cap { $script:drew2 = Show-MSLogo }
Assert-That (-not $script:drew2) 'a missing logo file draws nothing and does not fail'
Set-MSConfigValue 'logo.enabled' 'false'

Write-Section '[5] plugins'
$pl = @(Get-MSPlugins)
Assert-That ((@($pl | Where-Object { $_.Id -eq 'hello-world' }).Count -eq 1) -and (@($pl).Count -ge 3)) 'the shipped example plugins are listed'
Assert-That ((@($pl | Where-Object { $_.Enabled }).Count) -eq 0) 'none is enabled by default'
Set-MSPluginEnabled 'hello-world' $true
Assert-That (@((Get-MSConfig -Reload).plugins.enabled) -contains 'hello-world') 'enabling adds the id to the config'
Import-MSPlugins 'console'
Assert-That ($null -ne (Get-Command hello -ErrorAction SilentlyContinue)) 'an enabled plugin registers its console command'
$o = Cap { hello Tester }
Assert-That ($o -match 'Hello, Tester') 'and the command runs'
$threw = $false; try { Set-MSPluginEnabled 'no-such-plugin' $true } catch { $threw = $true }
Assert-That $threw 'enabling an unknown plugin is refused'
$threw = $false; try { Register-MSHook -Event 'NotAnEvent' -Script { } } catch { $threw = $true }
Assert-That $threw 'hooking an unknown event is refused'
$global:HookProbe = 0
Register-MSHook -Event SyncDone -Script { param($e) $global:HookProbe += $e.Value }
Register-MSHook -Event SyncDone -Script { param($e) throw 'a broken plugin' }
Register-MSHook -Event SyncDone -Script { param($e) $global:HookProbe += 10 }
[void](Cap { Invoke-MSHook 'SyncDone' @{ Value = 5 } })
Assert-That ($global:HookProbe -eq 15) 'hooks run in order and a broken hook does not stop the others'
Set-MSPluginEnabled 'hello-world' $false
Assert-That (@((Get-MSConfig -Reload).plugins.enabled) -notcontains 'hello-world') 'disabling removes it'

Write-Section '[6] the guard (off by default)'
Assert-That (-not (Test-MSGuardEnabled)) 'the guard is off by default'
Assert-That ((Assert-MSMachine 'test') -eq $true) 'with the guard off every machine is allowed'
$c = Invoke-MSSetup -Answers @{ guardEnabled = $true; guardPassphrase = 'open sesame'; recordVisits = $true; guardTitle = 'HALT'; guardMessage = 'Not on the list.'; visitFields = @('time', 'computer', 'reason') } -Quiet
Assert-That (($c.guard.enabled) -and ($c.guard.recordVisits) -and ($c.guard.title -eq 'HALT')) 'the guard settings are saved'
Assert-That (($c.guard.passphraseHash.Length -gt 20) -and (-not ((Get-Content -LiteralPath (Get-MSConfigPath) -Raw) -match 'open sesame'))) 'the passphrase is stored only as a salted hash'
Assert-That ((Test-MSGuardPassphrase 'open sesame') -and (-not (Test-MSGuardPassphrase 'Open Sesame'))) 'the passphrase check is exact'
Assert-That (-not (Test-MSMachineTrusted)) 'no machine is registered yet'
[void](Add-MSTrusted)
Assert-That ((Test-MSMachineTrusted) -and ((Assert-MSMachine 'test') -eq $true)) 'after registering, this machine is allowed'
Assert-That ((Get-Item -LiteralPath (Get-MSTrustFile) -Force).Attributes -band [IO.FileAttributes]::Hidden) 'the list of machines is a hidden file'
$env:MIRRORSTICK_FAKE_MACHINE = 'STRANGER-PC'
Assert-That (-not (Test-MSMachineTrusted)) 'another machine is not allowed'
$o = Cap { [void](Assert-MSMachine 'test') }
$res = Assert-MSMachine 'test'
Assert-That (($res -eq $false)) 'the check says no'
$sw = New-Object System.IO.StringWriter
$txt = (& { Show-MSGuardStop 'unit test' } 6>&1 | Out-String)
Assert-That (($txt -match [string][char]0x2588) -and ($txt -match 'Not on the list')) 'the STOP screen shows the big word and your message'
$vf = Get-MSVisitFile
Assert-That ((Test-Path -LiteralPath $vf) -and ((Get-Item -LiteralPath $vf -Force).Attributes -band [IO.FileAttributes]::Hidden)) 'the visit is recorded in a hidden file'
$v = (Get-Content -LiteralPath $vf -Encoding UTF8 | Select-Object -Last 1) | ConvertFrom-Json
Assert-That (($v.computer -eq 'STRANGER-PC') -and ($v.reason -eq 'unit test') -and $v.time) 'the record has the chosen fields'
Assert-That (($v.PSObject.Properties.Name -notcontains 'user') -and ($v.PSObject.Properties.Name -notcontains 'mac') -and ($v.PSObject.Properties.Name -notcontains 'biosSerial')) 'and no field you did not choose'
$t6 = Get-Tree (Join-Path $F.Store 'Mirror')
New-TestFile $F.Src 'g1.txt' 1
[void](Invoke-Sync 'pwsh')
Assert-That ($script:LastExit -eq 2 -and ($script:LastOut -match [string][char]0x2588) -and -not ($script:LastOut -match 'scanning')) 'a sync on a machine that is not registered is refused with the STOP screen'
Assert-That (Test-SameTree $t6 (Get-Tree (Join-Path $F.Store 'Mirror'))) 'and nothing is copied'
$env:MIRRORSTICK_FAKE_MACHINE = $null
[void](Invoke-Sync 'pwsh')
Assert-That ($script:LastExit -eq 0) 'on the registered machine the sync runs'
Set-MSConfigValue 'guard.recordVisits' 'false'
$n0 = @(Get-Content -LiteralPath $vf -Encoding UTF8).Count
$env:MIRRORSTICK_FAKE_MACHINE = 'OTHER-PC'; [void](Cap { [void](Assert-MSMachine 'test') }); $env:MIRRORSTICK_FAKE_MACHINE = $null
Assert-That (@(Get-Content -LiteralPath $vf -Encoding UTF8).Count -eq $n0) 'with recording off nothing is written'
Remove-MSTrusted (Get-MSMachine).Id
Assert-That (-not (Test-MSMachineTrusted)) 'unregistering a machine works'
Set-MSConfigValue 'guard.enabled' 'false'

Write-Section '[7] the leak scanner'
$scan = Join-Path $script:Repo 'tools\leak-scan.ps1'
$leakDir = Join-Path $F.Work 'leaky'; [void][IO.Directory]::CreateDirectory($leakDir)
Set-Content -LiteralPath (Join-Path $leakDir 'a.ps1') -Value ('$p = ''C:' + [string][char]92 + 'Users' + [string][char]92 + 'jdoe' + [string][char]92 + 'work''' + "`n" + '$mail = ''jdoe' + [string][char]64 + 'corp.example.org''' + "`n" + '$password = ''hunter2xyz''' + "`n" + '$ip = ''10.20.' + '30.40''')
[IO.File]::WriteAllBytes((Join-Path $leakDir 'prog.dll'), ([Text.Encoding]::ASCII.GetBytes('MZ' + [string][char]0 + 'binary with ACMECORP inside')))
Set-Content -LiteralPath (Join-Path $F.Work 'bl.txt') -Value "# test`nacmecorp"
$o = (& pwsh -NoProfile -File $scan -Path $leakDir -BlocklistFile (Join-Path $F.Work 'bl.txt') 2>&1 | Out-String); $script:LastOut = $o; $script:LastExit = $LASTEXITCODE
Assert-That ($LASTEXITCODE -eq 1) 'a folder with personal data is reported (exit 1)'
Assert-That (($o -match 'Windows user path') -and ($o -match 'e-mail address') -and ($o -match 'password assignment') -and ($o -match 'IPv4') -and ($o -match 'blocklisted "acmecorp"') -and ($o -match 'binary program')) 'user path, e-mail, password, IP, blocklist word in a binary and a shipped program are all caught'
$clean = Join-Path $F.Work 'clean'; [void][IO.Directory]::CreateDirectory($clean)
Set-Content -LiteralPath (Join-Path $clean 'ok.ps1') -Value ('$password = ''CHANGE-ME''' + "`n" + '# author: someone@users.noreply.github.com' + "`n" + '$x = ''C:' + [string][char]92 + 'Users' + [string][char]92 + 'Public' + [string][char]92 + 'x''')
$o = (& pwsh -NoProfile -File $scan -Path $clean 2>&1 | Out-String); $script:LastOut = $o; $script:LastExit = $LASTEXITCODE
Assert-That ($LASTEXITCODE -eq 0 -and $o -match 'CLEAN') 'placeholders, noreply addresses and the Public profile are not flagged'
$o = (& pwsh -NoProfile -File $scan -Path $script:Repo 2>&1 | Out-String); $script:LastOut = $o; $script:LastExit = $LASTEXITCODE
Assert-That ($LASTEXITCODE -eq 0) 'the MirrorStick repository itself is clean under the generic patterns'

Write-Result
exit $script:bad
