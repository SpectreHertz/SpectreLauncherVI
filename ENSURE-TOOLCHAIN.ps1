# Installs the toolchain needed to compile a custom Cargo build.
# Started elevated by the launcher when Rust or Visual Studio Build Tools is missing.
$ErrorActionPreference = 'Continue'
$log = Join-Path $env:TEMP 'spectre-toolchain.log'
function Log([string]$m) {
    $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $m
    Write-Host $line
    try { Add-Content -LiteralPath $log -Value $line -Encoding UTF8 } catch { }
}

Log 'Spectre Luncher VI - prerequisite installer'
$winget = Get-Command winget -ErrorAction SilentlyContinue
if (-not $winget) {
    Log 'winget not found: opening the official installers.'
    try { Start-Process 'https://rustup.rs' } catch { }
    try { Start-Process 'https://visualstudio.microsoft.com/downloads/' } catch { }
    Log 'Install Rust and Visual Studio Build Tools manually, then retry.'
    exit 1
}

$cargo = Join-Path $env:USERPROFILE '.cargo\bin\cargo.exe'
if (-not (Test-Path -LiteralPath $cargo) -and -not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    Log 'Installing Rust (rustup)...'
    & winget install --id Rustlang.Rustup -e --accept-source-agreements --accept-package-agreements
    Log "rustup winget exit=$LASTEXITCODE"
    $rustup = Join-Path $env:USERPROFILE '.cargo\bin\rustup.exe'
    if (Test-Path -LiteralPath $rustup) {
        Log 'Setting the stable Rust toolchain...'
        & $rustup default stable
        Log "rustup default exit=$LASTEXITCODE"
    }
} else {
    Log 'Rust/cargo already present.'
}

$pf86 = [Environment]::GetFolderPath('ProgramFilesX86')
$vswhere = Join-Path $pf86 'Microsoft Visual Studio\Installer\vswhere.exe'
$vs = ''
if (Test-Path -LiteralPath $vswhere) {
    $vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
}
if (-not $vs) {
    Log 'Installing Visual Studio 2022 Build Tools (C++ workload)...'
    & winget install --id Microsoft.VisualStudio.2022.BuildTools -e --accept-source-agreements --accept-package-agreements --override "--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
    Log "Visual Studio Build Tools winget exit=$LASTEXITCODE"
} else {
    Log 'Visual Studio Build Tools (C++) already present.'
}

$cargoOk = (Test-Path -LiteralPath $cargo) -or [bool](Get-Command cargo -ErrorAction SilentlyContinue)
$vsOk = $false
if (Test-Path -LiteralPath $vswhere) {
    $vsOk = [bool](& $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null)
}
Log "cargo=$cargoOk visual_studio=$vsOk"
if ($cargoOk -and $vsOk) {
    Log 'Prerequisites complete. Restart the launcher and retry the custom build.'
    exit 0
}
Log 'Prerequisites still missing. A restart may be required, then retry.'
exit 2
