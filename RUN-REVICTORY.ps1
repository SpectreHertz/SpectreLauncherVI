param(
    [ValidateSet('translate', 'warm', 'play')]
    [string]$Mode = 'play',
    [switch]$WarmAll,
    [string]$BuildId = 'revictory',
    [ValidateSet('series-s', 'series-x')]
    [string]$Console = 'series-s'
)
$ErrorActionPreference = 'Stop'
$root = if ((Split-Path -Leaf $PSScriptRoot) -eq 'scripts') { Split-Path -Parent $PSScriptRoot } else { $PSScriptRoot }
if (-not $root) { $root = (Get-Location).Path }
$cfg = $null
$cfgPath = Join-Path $root 'launcher-config.json'
if (Test-Path -LiteralPath $cfgPath) {
    try { $cfg = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json } catch { }
}
$b = if ($cfg -and $cfg.builds.$BuildId) { $cfg.builds.$BuildId } elseif ($cfg -and $cfg.builds.revictory) { $cfg.builds.revictory } else { $null }
$repo = if ($b) { Join-Path $root $b.repo } else { Join-Path $root 'builds\revictory' }
$home_ = if ($b) { Join-Path $root $b.home } else { Join-Path $root 'data\revictory' }
$gameDir = if ($cfg -and $cfg.gameDir) { [string]$cfg.gameDir } else { '' }
$game = Join-Path $gameDir 'game_scarlett_master.exe'
$env:VICTORY_CONFIG = Join-Path $home_ 'victory.toml'
$env:VICTORY_GAME_DIR = $gameDir
$env:VICTORY_DATA_DIR = Join-Path $home_ 'data'
$env:VICTORY_CACHE_DIR = Join-Path $home_ 'cache'

# FidelityFX (FSR 3.1): per-user folder, otherwise the DLLs shipped with the build.
$ffx = Join-Path $home_ 'fidelityfx'
if (-not (Test-Path -LiteralPath $ffx)) {
    $alt = Join-Path $repo 'bin\fidelityfx-2.4.0'
    if (Test-Path -LiteralPath $alt) { $ffx = $alt }
}
if (Test-Path -LiteralPath $ffx) { $env:VICTORY_FIDELITYFX_DIR = $ffx }
else { Remove-Item Env:VICTORY_FIDELITYFX_DIR -ErrorAction SilentlyContinue }

New-Item -ItemType Directory -Force -Path $home_, (Join-Path $home_ 'cache'), (Join-Path $home_ 'data') | Out-Null

$args = @('-Exe', $game, '-Console', $Console, '-Fsr3', 'quality', '-Build', 'release')
switch ($Mode) {
    'translate' { $args += '-Shaders' }
    'warm' {
        if ($WarmAll) { $args += '-WarmAll' } else { $args += '-Warm' }
    }
    'play' { $args += '-Log' }
}
$script = Join-Path $repo 'scripts\play.ps1'
if (-not (Test-Path -LiteralPath $script)) { throw "play.ps1 non trovato: $script" }
& powershell -NoProfile -ExecutionPolicy Bypass -File $script @args
