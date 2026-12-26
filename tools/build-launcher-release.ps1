param(
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $OutDir) { $OutDir = Join-Path $root 'dist' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$stage = Join-Path $env:TEMP ('spectre-launcher-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $stage | Out-Null

$files = @(
    'Spectre-Launcher-VI-v2.ps1',
    'Spectre-Launcher-VI-v2.xaml',
    'SpectreLauncherVI.cmd',
    'PATCH-PAGEFILE.ps1',
    'README.md',
    'RUN-REVICTORY.ps1',
    'Spectre-Launcher-VI.ico',
    'ENSURE-TOOLCHAIN.ps1',
    'TELEMETRY.ps1',
    'APPLY-UPDATE.ps1',
    'SpectreLauncherVI.exe'
)
foreach ($f in $files) {
    Copy-Item -LiteralPath (Join-Path $root $f) -Destination (Join-Path $stage $f) -Force
}
Copy-Item -LiteralPath (Join-Path $root 'scripts') -Destination (Join-Path $stage 'scripts') -Recurse -Force
if (Test-Path -LiteralPath (Join-Path $root 'assets')) {
    Copy-Item -LiteralPath (Join-Path $root 'assets') -Destination (Join-Path $stage 'assets') -Recurse -Force
}
if (Test-Path -LiteralPath (Join-Path $root 'brands')) {
    Copy-Item -LiteralPath (Join-Path $root 'brands') -Destination (Join-Path $stage 'brands') -Recurse -Force
}

$zip = Join-Path $OutDir 'SpectreLauncherVI-launcher.zip'
if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -Force
Remove-Item -LiteralPath $stage -Recurse -Force

$sha = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
Write-Host "ZIP:    $zip"
Write-Host "SHA256: $sha"
Write-Host ''
Write-Host 'Upload the ZIP to a GitHub release, then set launcher-version.json:'
Write-Host '  version = the new launcher version'
Write-Host '  url     = the release asset URL'
Write-Host "  sha256  = $sha"
