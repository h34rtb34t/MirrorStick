<#
  test-sync.ps1 - the sync engine on fake folders. Usage: pwsh -File tests\test-sync.ps1 [-Shell pwsh|powershell]
  The real source and any real stick are never touched.
#>
param([string]$Shell = 'pwsh', [string]$WorkDir = '')
. (Join-Path $PSScriptRoot '_lib.ps1')
if (-not $WorkDir) { $WorkDir = Join-Path $PSScriptRoot ('.work\sync-' + $Shell) }
$sz = Find-SevenZip
if (-not $sz) { Write-Host 'No 7-Zip found. Run tools\Install-7zip.ps1 first.' -ForegroundColor Red; exit 2 }
$PASS = 'unit-test-pass'
$F = New-Fake -Work $WorkDir
$src = $F.Src; $mir = Join-Path $F.Store 'Mirror'; $arc = Join-Path $F.Store '_archive'
function Get-Zips { return @(Get-ChildItem -LiteralPath $arc -Filter *.zip -ErrorAction SilentlyContinue | Sort-Object Name) }

New-TestFile $src 'a.txt' 2; New-TestFile $src 'sub\b.dwg' 5; New-TestFile $src 'piping & more\c e.txt' 3; New-TestFile $src 'big.pdf' 2048; New-TestFile $src 'x1\same.bin' 4; New-TestFile $src 'x2\same.bin' 4
[void][IO.Directory]::CreateDirectory((Join-Path $src 'emptydir'))
New-TestFile $src ('deep\' + ('d' * 40 + '\') * 2 + 'file.txt') 1

Write-Section ('[1] first sync into an empty mirror   (' + $Shell + ')')
[void](Invoke-Sync $Shell)
Assert-That ($script:LastExit -eq 0) 'exit 0'
Assert-That (Test-SameTree (Get-Tree $src) (Get-Tree $mir)) 'the mirror equals the source (names, sizes, hashes, empty folder)'
Assert-That ((Get-Zips).Count -eq 0) 'no zip (nothing to archive yet)'
Assert-That ($script:LastOut -match 'DONE') 'DONE line'

Write-Section '[2] second sync, nothing changed'
[void](Invoke-Sync $Shell)
Assert-That ($script:LastExit -eq 0 -and $script:LastOut -match 'already identical') 'nothing to do'

Write-Section '[3] change, new, delete, move, rename'
$oldA = [IO.File]::ReadAllBytes((Join-Path $src 'a.txt'))
Set-Content -LiteralPath (Join-Path $src 'a.txt') -Value 'new content of a'; (Get-Item (Join-Path $src 'a.txt')).LastWriteTime = [datetime]'2026-12-10 09:00:00'
New-TestFile $src 'd.txt' 1 '2026-12-10 09:00:00'
Remove-Item -LiteralPath (Join-Path $src 'sub\b.dwg')
[void][IO.Directory]::CreateDirectory((Join-Path $src 'moved here'))
Move-Item -LiteralPath (Join-Path $src 'piping & more\c e.txt') -Destination (Join-Path $src 'moved here\c e.txt')
Rename-Item -LiteralPath (Join-Path $src 'big.pdf') -NewName 'big_renamed.pdf'
Move-Item -LiteralPath (Join-Path $src 'x1\same.bin') (Join-Path $src 'x1\one.bin'); Move-Item -LiteralPath (Join-Path $src 'x2\same.bin') (Join-Path $src 'x2\two.bin')
[void][IO.Directory]::CreateDirectory((Join-Path $mir 'ro')); Set-Content -LiteralPath (Join-Path $mir 'ro\ro.txt') -Value 'read only in the mirror'; (Get-Item (Join-Path $mir 'ro\ro.txt')).IsReadOnly = $true
[void](Invoke-Sync $Shell)
Assert-That ($script:LastExit -eq 0) 'exit 0'
Assert-That (Test-SameTree (Get-Tree $src) (Get-Tree $mir)) 'the mirror equals the source again'
Assert-That ((Get-Zips).Count -eq 1) 'exactly one zip'
$z = (Get-Zips)[0].FullName
& $sz t '-pWRONG' $z 2>&1 | Out-Null
Assert-That ($LASTEXITCODE -ne 0) 'the zip does NOT open with a wrong password'
$lst = & $sz l -slt "-p$PASS" $z 2>&1 | Out-String
Assert-That ($lst -match 'Method = .*AES') 'the zip is AES encrypted'
Assert-That (($lst -match 'a\.txt') -and ($lst -match 'b\.dwg') -and ($lst -match 'ro\.txt') -and ($lst -match '_ARCHIVED_FILES\.txt')) 'it holds the old a.txt, the removed b.dwg and ro.txt, and the list'
Assert-That (-not ($lst -match 'big')) 'the renamed file is NOT zipped (detected as a rename)'
Assert-That (-not ($lst -match 'c .\.txt')) 'the moved file is NOT zipped (detected as a move)'
$ex = Join-Path $F.Work 'extract'; & $sz x -y "-p$PASS" "-o$ex" $z | Out-Null
Assert-That (([IO.File]::ReadAllBytes((Join-Path $ex 'a.txt')) -join ',') -eq ($oldA -join ',')) 'the extracted a.txt is the OLD version'
Assert-That ($script:LastOut -match 'MOVED') 'MOVED lines shown'
Assert-That (-not (Test-Path -LiteralPath (Join-Path $mir 'ro'))) 'the read-only removed file and its folder are gone from the mirror'
Assert-That (-not (Get-ChildItem -LiteralPath $mir -Recurse -Force -File | Where-Object { $_.Name -match '^~[0-9a-f]{6}$' })) 'no temporary files left'
Assert-That (-not (Test-Path -LiteralPath (Join-Path $arc 'run-in-progress.txt'))) 'no leftover marker'
Assert-That ((Get-Content -LiteralPath (Join-Path $arc 'last-run.txt') -Raw) -match 'OK') 'last-run.txt says OK'
Assert-That ((Test-Path -LiteralPath (Join-Path $arc 'log'))) 'a log was written'

Write-Section '[4] dry run changes nothing'
Set-Content -LiteralPath (Join-Path $src 'a.txt') -Value 'third version'; (Get-Item (Join-Path $src 'a.txt')).LastWriteTime = [datetime]'2026-12-12 09:00:00'
Remove-Item -LiteralPath (Join-Path $src 'd.txt')
$t1 = Get-Tree $mir; $zc = (Get-Zips).Count
[void](Invoke-Sync $Shell @('-Dry'))
Assert-That ($script:LastExit -eq 0 -and $script:LastOut -match 'DRY RUN finished') 'the plan is shown, exit 0'
Assert-That ((Test-SameTree $t1 (Get-Tree $mir)) -and ((Get-Zips).Count -eq $zc)) 'mirror and archive unchanged'
Assert-That ($script:LastOut -match 'CHANGED' -and $script:LastOut -match 'REMOVED') 'the plan lists the changes'

Write-Section '[5] a file that is open elsewhere is skipped and retried'
New-TestFile $src 'locked.dwg' 3 '2026-12-12 09:00:00'
$fs = [IO.File]::Open((Join-Path $src 'locked.dwg'), 'Open', 'ReadWrite', 'None')
[void](Invoke-Sync $Shell)
$fs.Close()
Assert-That ($script:LastExit -eq 1 -and $script:LastOut -match 'COULD NOT COPY') 'exit 1 and the file is listed in red'
Assert-That (-not (Test-Path -LiteralPath (Join-Path $mir 'locked.dwg'))) 'no half file in the mirror'
Assert-That (Test-Path -LiteralPath (Join-Path $mir 'a.txt')) 'the other changes were applied'
[void](Invoke-Sync $Shell)
Assert-That ($script:LastExit -eq 0 -and (Test-Path -LiteralPath (Join-Path $mir 'locked.dwg'))) 'the next run copies it'

Write-Section '[6] safety stops change nothing'
$t2 = Get-Tree $mir; $zc = (Get-Zips).Count
[void](Invoke-Sync $Shell @('-Source', (Join-Path $F.Work 'does-not-exist')))
Assert-That ($script:LastExit -eq 2 -and $script:LastOut -match 'not reachable') 'unreachable source: stop, exit 2'
$half = Join-Path $F.Work 'half'; [void][IO.Directory]::CreateDirectory($half); Set-Content -LiteralPath (Join-Path $half 'one.txt') 'x'
[void](Invoke-Sync $Shell @('-Source', $half))
Assert-That ($script:LastExit -eq 2 -and $script:LastOut -match 'less than') 'a source with far fewer files: stop (the percentage rule)'
$empty = Join-Path $F.Work 'empty'; [void][IO.Directory]::CreateDirectory($empty)
[void](Invoke-Sync $Shell @('-Source', $empty))
Assert-That ($script:LastExit -eq 2 -and $script:LastOut -match 'empty') 'an empty source: stop'
Assert-That ((Test-SameTree $t2 (Get-Tree $mir)) -and ((Get-Zips).Count -eq $zc)) 'mirror and archive untouched by all three'

Write-Section '[7] an interrupted run is cleaned up'
Set-Content -LiteralPath (Join-Path $mir 'sub\~0abc12') -Value 'half file'; Set-Content -LiteralPath (Join-Path $arc 'run-in-progress.txt') -Value 'run started'
$zc = (Get-Zips).Count
[void](Invoke-Sync $Shell)
Assert-That ($script:LastExit -eq 0 -and $script:LastOut -match 'interrupted') 'the interruption is reported'
Assert-That (-not (Test-Path -LiteralPath (Join-Path $mir 'sub\~0abc12'))) 'the half file is removed'
Assert-That ((Get-Zips).Count -eq $zc) 'it was not archived as a real file'
Assert-That (-not (Test-Path -LiteralPath (Join-Path $arc 'run-in-progress.txt'))) 'the marker is cleared'

Write-Section '[8] paths longer than 260 characters'
$longDir = Join-Path $src ('toolong\' + ('L' * 120 + '\') * 2)
[void][IO.Directory]::CreateDirectory($longDir)
Set-Content -LiteralPath (Join-Path $longDir 'f.txt') -Value 'long one'; Set-Content -LiteralPath (Join-Path $longDir 'g.txt') -Value 'long two'
Assert-That (($longDir.Length + 6) -gt 270) 'the test path is really over 260 characters'
[void](Invoke-Sync $Shell)
Assert-That ($script:LastExit -eq 0 -and (Test-SameTree (Get-Tree $src) (Get-Tree $mir))) 'synced, mirror equals source'
$zc = (Get-Zips).Count
Set-Content -LiteralPath (Join-Path $longDir 'f.txt') -Value 'long one CHANGED'; Remove-Item -LiteralPath (Join-Path $longDir 'g.txt')
[void](Invoke-Sync $Shell)
Assert-That ($script:LastExit -eq 0 -and (Test-SameTree (Get-Tree $src) (Get-Tree $mir)) -and (Get-Zips).Count -eq $zc + 1) 'change and delete on long paths work, one new zip'
$lst = & $sz l -slt "-p$PASS" ((Get-Zips)[-1].FullName) 2>&1 | Out-String
Assert-That (($lst -match 'f\.txt') -and ($lst -match 'g\.txt')) 'the zip holds the old f.txt and the removed g.txt'
Remove-Item -LiteralPath (Join-Path $src 'toolong') -Recurse -Force
[void](Invoke-Sync $Shell)
Assert-That ($script:LastExit -eq 0 -and (Test-SameTree (Get-Tree $src) (Get-Tree $mir))) 'the whole long-path folder is removed from the mirror too'

Write-Section '[9] help options never start a sync'
$t3 = Get-Tree $mir; $zc = (Get-Zips).Count
foreach ($h in '-h', '-Help', '--help', 'help') { [void](Invoke-Sync $Shell @($h)); Assert-That ($script:LastExit -eq 0 -and $script:LastOut -match 'USAGE' -and -not ($script:LastOut -match 'scanning')) ("'" + $h + "' shows the help and starts nothing") }
[void](Invoke-Sync $Shell @('--bogus'))
Assert-That ($script:LastExit -eq 2 -and $script:LastOut -match 'Unknown option' -and -not ($script:LastOut -match 'scanning')) 'an unknown option is refused'
Assert-That ((Test-SameTree $t3 (Get-Tree $mir)) -and ((Get-Zips).Count -eq $zc)) 'nothing changed'

Write-Section '[10] pin the source server'
$srvFile = Join-Path (Split-Path -Parent $F.Cfg) 'source-server.txt'
Set-FakeConfig $F @{ 'source.pinServer' = $true }
New-TestFile $src 'pin_probe_1.txt' 1 '2026-12-14 09:00:00'
[void](Invoke-Sync $Shell @('-Dry', '-ServerId', '\\SRV1\Share'))
Assert-That ($script:LastExit -eq 0 -and $script:LastOut -match 'not recorded yet' -and -not (Test-Path -LiteralPath $srvFile)) 'a dry run says it is not recorded and records nothing'
[void](Invoke-Sync $Shell @('-ServerId', '\\SRV1\Share'))
Assert-That ($script:LastOut -match 'Source server recorded' -and (Test-Path -LiteralPath $srvFile) -and ((Get-Content -LiteralPath $srvFile -Raw).Trim() -eq ([string][char]92 + [string][char]92 + 'srv1' + [string][char]92 + 'share'))) 'the first real run records the server'
New-TestFile $src 'pin_probe_2.txt' 1 '2026-12-15 09:00:00'
$t4 = Get-Tree $mir; $zc = (Get-Zips).Count
[void](Invoke-Sync $Shell @('-ServerId', '\\EVIL\Share'))
Assert-That ($script:LastExit -eq 2 -and $script:LastOut -match 'expects') 'a different server is refused (exit 2)'
Assert-That ((Test-SameTree $t4 (Get-Tree $mir)) -and ((Get-Zips).Count -eq $zc)) 'nothing copied, nothing archived'
[void](Invoke-Sync $Shell @('-ServerId', '\\SRV1\SHARE'))
Assert-That ($script:LastExit -eq 0 -and (Test-Path -LiteralPath (Join-Path $mir 'pin_probe_2.txt'))) 'the right server (any letter case) works'
[void](Invoke-Sync $Shell @('-PinServer', '-ServerId', '\\NEW\Share'))
Assert-That ($script:LastExit -eq 0 -and ((Get-Content -LiteralPath $srvFile -Raw).Trim() -like '*new*')) '-PinServer accepts a new server on purpose'
Set-FakeConfig $F @{ 'source.pinServer' = $false }

Write-Section '[11] the archive password'
Remove-Item Env:\MIRRORSTICK_PASSWORD -ErrorAction SilentlyContinue
Set-Content -LiteralPath (Join-Path $src 'a.txt') -Value 'needs a password to archive'; (Get-Item (Join-Path $src 'a.txt')).LastWriteTime = [datetime]'2026-12-18 09:00:00'
$t5 = Get-Tree $mir
[void](Invoke-Sync $Shell)
Assert-That ($script:LastExit -eq 2 -and $script:LastOut -match 'password is needed' -and (Test-SameTree $t5 (Get-Tree $mir))) 'no password available: stop before changing anything'
[void](Invoke-Sync $Shell @('-Password', 'given-on-the-command-line'))
Assert-That ($script:LastExit -eq 0) 'a password given with -Password works'
$lastZip = (Get-Zips)[-1].FullName
& $sz t '-pgiven-on-the-command-line' $lastZip 2>&1 | Out-Null
Assert-That ($LASTEXITCODE -eq 0) 'and that zip opens with exactly that password'
Set-FakeConfig $F @{ 'archive.encrypt' = $false }
Set-Content -LiteralPath (Join-Path $src 'a.txt') -Value 'no encryption this time'; (Get-Item (Join-Path $src 'a.txt')).LastWriteTime = [datetime]'2026-12-18 10:00:00'
[void](Invoke-Sync $Shell)
$plain = (Get-Zips)[-1].FullName
& $sz t $plain 2>&1 | Out-Null
Assert-That ($script:LastExit -eq 0 -and $LASTEXITCODE -eq 0) 'with encryption off the zip opens without a password'
$env:MIRRORSTICK_PASSWORD = 'unit-test-pass'

Write-Section '[12] plugins hook into the sync'
Set-FakeConfig $F @{ 'plugins.enabled' = @('sync-report') ; 'archive.encrypt' = $true }
Set-Content -LiteralPath (Join-Path $src 'a.txt') -Value 'plugin run'; (Get-Item (Join-Path $src 'a.txt')).LastWriteTime = [datetime]'2026-12-18 11:00:00'
[void](Invoke-Sync $Shell)
Assert-That ($script:LastExit -eq 0 -and @(Get-ChildItem -LiteralPath $arc -Filter 'report-*.md').Count -ge 1) 'the sync-report plugin wrote a report after the sync'
Assert-That ((Get-Content -LiteralPath (Get-ChildItem -LiteralPath $arc -Filter 'report-*.md' | Select-Object -First 1).FullName -Raw) -match 'Sync report') 'and it has the expected content'

Write-Result
exit $script:bad
