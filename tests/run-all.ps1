<#
  run-all.ps1 - runs every test in PowerShell 7 and Windows PowerShell 5.1 (whichever are installed).
  Needs 7-Zip once:  powershell -File tools\Install-7zip.ps1
  Usage:  pwsh -File tests\run-all.ps1
#>
$repo = Split-Path -Parent $PSScriptRoot
$failed = 0
$shells = @(); foreach ($s in 'pwsh', 'powershell') { if (Get-Command $s -ErrorAction SilentlyContinue) { $shells += $s } }
foreach ($sh in $shells) {
    Write-Host ("`n===== sync tests, sync engine run by " + $sh + ' =====') -ForegroundColor Cyan
    $runner = 'powershell'; if (Get-Command pwsh -ErrorAction SilentlyContinue) { $runner = 'pwsh' }   # the test itself needs long-path support, so PowerShell 7 drives it
    & $runner -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'test-sync.ps1') -Shell $sh
    if ($LASTEXITCODE -ne 0) { $failed++ }
}
foreach ($sh in $shells) {
    Write-Host ("`n===== feature tests under " + $sh + ' =====') -ForegroundColor Cyan
    & $sh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'test-features.ps1')
    if ($LASTEXITCODE -ne 0) { $failed++ }
}
Write-Host ''
if ($failed -eq 0) { Write-Host 'ALL TEST SUITES PASSED' -ForegroundColor Green; exit 0 }
Write-Host ($failed.ToString() + ' test suite run(s) FAILED') -ForegroundColor Red; exit 1
