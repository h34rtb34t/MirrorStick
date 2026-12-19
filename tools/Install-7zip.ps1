<#
  Install-7zip.ps1 - downloads the official 7-Zip command-line tool (7za.exe) into this folder.
  Both files come from the official 7-Zip release on GitHub and are checked against pinned SHA-256 hashes
  before anything is unpacked. Nothing is installed system-wide.
#>
[CmdletBinding()]
param([switch]$Force)
$ErrorActionPreference = 'Stop'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

$version  = '26.06'
$base     = 'https://github.com/ip7z/7zip/releases/download/' + $version
$files    = @(
    @{ Name = '7zr.exe';          Sha256 = 'E80DB2DAD715A6C5ADABE292D31ED54E11F4E9B99CA349827B50573B175891BC' },
    @{ Name = '7z2606-extra.7z';  Sha256 = '396C180F12D2247C24B0B1FCD482C6FC2A2700F61211FFEDE1061DD971F5E104' }
)
$target = Join-Path $PSScriptRoot '7za.exe'
if ((Test-Path -LiteralPath $target) -and -not $Force) { Write-Host ('7za.exe is already here: ' + $target); exit 0 }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('mirrorstick-7zip-' + [Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($tmp)
try {
    foreach ($f in $files) {
        $dest = Join-Path $tmp $f.Name
        Write-Host ('downloading ' + $f.Name + ' ...')
        Invoke-WebRequest -Uri ($base + '/' + $f.Name) -OutFile $dest -UseBasicParsing
        $got = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
        if ($got -ne $f.Sha256) { throw ('SHA-256 of ' + $f.Name + ' does not match the pinned value. Expected ' + $f.Sha256 + ' got ' + $got + '. Nothing was installed.') }
    }
    $out = Join-Path $tmp 'x'
    & (Join-Path $tmp '7zr.exe') x -y ('-o' + $out) (Join-Path $tmp '7z2606-extra.7z') | Out-Null
    $exe = Join-Path (Join-Path $out 'x64') '7za.exe'
    if (-not [Environment]::Is64BitOperatingSystem) { $exe = Join-Path $out '7za.exe' }
    if (-not (Test-Path -LiteralPath $exe)) { throw '7za.exe was not found in the downloaded package.' }
    Copy-Item -LiteralPath $exe -Destination $target -Force
    Write-Host ('installed ' + $target)
}
finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }