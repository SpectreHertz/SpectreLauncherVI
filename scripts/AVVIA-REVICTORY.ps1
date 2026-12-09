param(
    [switch]$ClearCaches,
    [switch]$NoBackup,
    [switch]$NoUpdateCheck,
    [string]$BuildId = 'revictory',
    [ValidateSet('series-s', 'series-x')]
    [string]$Console = 'series-s'
)
$ErrorActionPreference = 'Continue'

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
$cache = Join-Path $home_ 'cache'
$data = Join-Path $home_ 'data'
$backups = Join-Path $home_ 'backups'

Add-Type -AssemblyName PresentationFramework

function Show-Info([string]$text, [string]$title) {
    [System.Windows.MessageBox]::Show($text, $title) | Out-Null
}

if (-not (Test-Path -LiteralPath $game)) {
    Show-Info "Game not found:`n$game`n`nSet the game folder in the launcher settings (gear)." 'VIctory - game folder'
    exit 1
}

# ----- Pulizia cache (comando separato: NON tocca salvataggi/settings) -----
if ($ClearCaches) {
    $answer = [System.Windows.MessageBox]::Show(
        "Cancellare le cache ricostruibili?`n`n- shaders`n- pipelines`n- images`n`nSalvataggi e impostazioni restano. Al prossimo avvio verranno ricostruite (puo' richiedere minuti).",
        'VIctory - Pulisci cache',
        [System.Windows.MessageBoxButton]::YesNo,
        [System.Windows.MessageBoxImage]::Warning)
    if ($answer -ne [System.Windows.MessageBoxResult]::Yes) { exit 0 }
    $freed = 0
    foreach ($sub in @('shaders', 'pipelines', 'images')) {
        $dir = Join-Path $cache $sub
        if (Test-Path -LiteralPath $dir) {
            $b = (Get-ChildItem -LiteralPath $dir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
            if (-not $b) { $b = 0 }
            Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
            $freed += $b
        }
    }
    Show-Info ("Cache pulite: {0:N0} MB liberati.`nAl prossimo avvio verranno ricostruite." -f ($freed / 1MB)) 'VIctory - Pulisci cache'
    exit 0
}

$env:VICTORY_CONFIG = Join-Path $home_ 'victory.toml'
$env:VICTORY_GAME_DIR = $gameDir
$env:VICTORY_DATA_DIR = $data
$env:VICTORY_CACHE_DIR = $cache

# FidelityFX (FSR 3.1): use the per-user folder when present, otherwise the
# DLLs shipped with the build in bin\fidelityfx-2.4.0.
$ffx = Join-Path $home_ 'fidelityfx'
if (-not (Test-Path -LiteralPath $ffx)) {
    $alt = Join-Path $repo 'bin\fidelityfx-2.4.0'
    if (Test-Path -LiteralPath $alt) { $ffx = $alt }
}
if (Test-Path -LiteralPath $ffx) { $env:VICTORY_FIDELITYFX_DIR = $ffx }
else { Remove-Item Env:VICTORY_FIDELITYFX_DIR -ErrorAction SilentlyContinue }

New-Item -ItemType Directory -Force -Path $home_, $cache, $data, $backups | Out-Null

# Gia' in esecuzione: non avviarne una seconda copia.
if (Get-Process victory -ErrorAction SilentlyContinue) { exit 0 }

# ----- Backup salvataggi (ultimi 10) -----
if (-not $NoBackup -and (Test-Path -LiteralPath $data)) {
    New-Item -ItemType Directory -Force -Path $backups | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $dest = Join-Path $backups "data-$stamp"
    Copy-Item -LiteralPath $data -Destination $dest -Recurse -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath $backups -Directory -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -Skip 10 |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

# ----- Check aggiornamenti GitHub (release, come il launcher upstream) -----
if (-not $NoUpdateCheck) {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $updateRepo = if ($b -and $b.updateRepo) { [string]$b.updateRepo } else { 'ReTerryDavis/ReVIctory' }
        $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$updateRepo/releases/latest" `
            -Headers @{ 'User-Agent' = 'VIctory-Launcher' } -TimeoutSec 6
        $tag = [string]$rel.tag_name
        $url = [string]$rel.html_url
        $cur = $null
        $cargoToml = Join-Path $repo 'apps\victory\Cargo.toml'
        if (Test-Path -LiteralPath $cargoToml) {
            $m = Select-String -LiteralPath $cargoToml -Pattern '^\s*version\s*=\s*"([^"]+)"' | Select-Object -First 1
            if ($m) { $cur = $m.Matches[0].Groups[1].Value }
        }
        if (-not $cur) {
            try { $t = git -C $repo describe --tags --abbrev=0 2>$null; if ($t) { $cur = $t.Trim().TrimStart('v','V') } } catch { }
        }
        if (-not $cur) { $cur = '0.0.0' }
        function Convert-Version([string]$v) {
            $v = $v.Trim().TrimStart('v', 'V')
            return @($v -split '[.-]' | ForEach-Object { [int]($_ -replace '\D', '0') })
        }
        $a = Convert-Version $tag
        $b = Convert-Version $cur
        $newer = $false
        for ($i = 0; $i -lt [Math]::Max($a.Count, $b.Count); $i++) {
            $x = if ($i -lt $a.Count) { $a[$i] } else { 0 }
            $y = if ($i -lt $b.Count) { $b[$i] } else { 0 }
            if ($x -gt $y) { $newer = $true; break }
            if ($x -lt $y) { $newer = $false; break }
        }
        if ($newer -and $tag) {
            $ans = [System.Windows.MessageBox]::Show(
                "Disponibile la release $tag (questa build: $cur).`n`nAprire la pagina della release?",
                'VIctory - Aggiornamento disponibile',
                [System.Windows.MessageBoxButton]::YesNo,
                [System.Windows.MessageBoxImage]::Information)
            if ($ans -eq [System.Windows.MessageBoxResult]::Yes -and $url) { Start-Process $url }
        }
    } catch { }
}

# ----- Gioco -----
# La traduzione shader e il warm delle pipeline restano nella pagina
# "Pipelines e Shader" del launcher. Al primo avvio il gioco compila da solo
# quello che serve, mostrando l'avanzamento.
$opt = if ($b -and $b.launchOptions) { $b.launchOptions } else { $null }
function Get-OptState([string]$id, [bool]$defEnabled, [string]$defValue = '') {
    if ($opt) {
        $p = $opt.PSObject.Properties[$id]
        if ($p -and $p.Value) { return @{ Enabled = [bool]$p.Value.enabled; Value = [string]$p.Value.value } }
    }
    return @{ Enabled = $defEnabled; Value = $defValue }
}
$more = @{
    VICTORY_DSTORAGE_PRIORITY = 'normal'
    VICTORY_LOD_SCALE = '0.65'
    VICTORY_SMALL_CULL = '1.75'
    VICTORY_FRAME_INTERVAL_MS = '0'
    VICTORY_TITLE_QUALITY = 'directionalShadowQuality=0,localShadowQuality=1,terrainShadowQuality=0,volumetricsQuality=1,volumetricsRaymarchQuality=0,waterQuality=2,decalQuality=1,computeScratchQuality=1'
}
$playArgs = @{ Exe = $game; Console = $Console; Build = 'release' }
$st = Get-OptState 'borderless' $true
if ($st.Enabled) { $playArgs['Borderless'] = $true }
$st = Get-OptState 'dualsense' $true
if ($st.Enabled) { $playArgs['DualSense'] = $true }
$st = Get-OptState 'log' $true
if ($st.Enabled) { $playArgs['Log'] = $true }
$st = Get-OptState 'frameGen' $false
$more['VICTORY_FSR_FRAMEGEN'] = if ($st.Enabled) { '1' } else { '0' }
if ($st.Enabled) { $playArgs['FrameGen'] = $true }
$st = Get-OptState 'rayTracing' $false
if ($st.Enabled) { $playArgs['RayTracing'] = $true }
$st = Get-OptState 'skipIntro' $false
if ($st.Enabled) { $playArgs['SkipIntro'] = $true }
$st = Get-OptState 'fsrProfile' $true 'quality'
$fsrProfile = if ($st.Value) { $st.Value } else { 'quality' }
$stV = Get-OptState 'fsrVersion' $false '4'
if ($stV.Enabled) {
    $playArgs['Fsr4K'] = $fsrProfile
    $playArgs['FsrVersion'] = [int]$stV.Value
} elseif ($st.Enabled) {
    $playArgs['Fsr3'] = $fsrProfile
}
$playArgs['More'] = $more
$extraTokens = @()
$extra = ''
if ($opt) {
    $ep = $opt.PSObject.Properties['extraArgs']
    if ($ep -and $ep.Value) { $extra = [string]$ep.Value.value }
}
if ($extra) { $extraTokens = @($extra -split '\s+' | Where-Object { $_ }) }
& (Join-Path $repo 'scripts\play.ps1') @playArgs @extraTokens
