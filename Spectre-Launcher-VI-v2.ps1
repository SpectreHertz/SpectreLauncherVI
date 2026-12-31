param([switch]$Test)

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class WinDrag {
  [DllImport("user32.dll")] public static extern bool ReleaseCapture();
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, int Msg, IntPtr wParam, IntPtr lParam);
}
"@

$ErrorActionPreference = 'Continue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
$root = if ($env:SPECTRE_HOST_ROOT) { $env:SPECTRE_HOST_ROOT } else { $PSScriptRoot }
if (-not $root) { $root = (Get-Location).Path }
$configPath = Join-Path $root 'launcher-config.json'
$cargo = if ($env:CARGO) { $env:CARGO } elseif (Test-Path (Join-Path $env:USERPROFILE '.cargo\bin\cargo.exe')) { Join-Path $env:USERPROFILE '.cargo\bin\cargo.exe' } else { 'cargo' }
$git = ''
if ($env:GIT) { $git = $env:GIT }
elseif (Get-Command git -ErrorAction SilentlyContinue) { $git = (Get-Command git).Source }
else {
    $gitCandidates = @()
    if ($env:ProgramFiles) { $gitCandidates += (Join-Path $env:ProgramFiles 'Git\cmd\git.exe') }
    if (${env:ProgramFiles(x86)}) { $gitCandidates += (Join-Path ${env:ProgramFiles(x86)} 'Git\cmd\git.exe') }
    if ($env:LOCALAPPDATA) { $gitCandidates += (Join-Path $env:LOCALAPPDATA 'Programs\Git\cmd\git.exe') }
    $gitFound = $gitCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ($gitFound) { $git = $gitFound }
}
$xamlPath = Join-Path $root 'Spectre-Launcher-VI-v2.xaml'
$icoPath = Join-Path $root 'Spectre-Launcher-VI.ico'

$script:lang = 'it'
$script:appVersion = '2.13.0'
$script:buildId = 'larpcity'
$script:initializing = $true
$script:dragging = $false
$script:cacheSizeCache = @{}
$script:modLatest = @{}
$script:modUpdatesNotified = $false
$script:modCheckJob = $null
$script:modCheckTimer = $null
$script:cfg = $null
$script:buildProc = $null
$script:buildLog = $null
$script:buildLogLines = 0
$script:buildIdRunning = ''
$script:sourceBuildCtx = $null
$script:launcherAutoTimer = $null
$script:lastAutoUpdateCheck = [DateTime]::MinValue
$script:launcherNotifiedVersion = ''
$script:updateProc = $null
$script:updateStatusPath = ''
$script:updateRunning = $false
$script:lastUpdateMsg = ''
$script:crashWatch = @{}
$script:crashWatchBuild = ''
$script:crashBaseline = $true
$script:suppressComboEvents = $false
$script:launchRows = @()
$script:toasts = @{}
$script:toastSeq = 0
$script:autoUpdateJob = $null
$script:autoUpdateTimer = $null
$script:pendingLauncherUpdate = $null
$script:autoBuildJob = $null
$script:autoBuildTimer = $null
$script:pendingBuildUpdate = $null
$script:pendingCommits = $null
$script:postCompileBuild = ''
$script:postCompilePrepare = $false
$script:buildUpdateTags = @{}
$script:modalResult = ''
$script:modalFrame = $null
$script:modalState = @{ Result = '' }
$script:downloadState = @{ Cancelled = $false }
$script:autoBuildId = ''
$script:autoBuildName = ''
$script:versionCache = @{}
$script:versionComboBuild = ''
$script:versionComboCustom = ''
$script:versionFilling = $false
$script:versionPending = $false
$script:versionTimer = $null
$script:dlError = $null
$script:activeDownloadJob = $null
$script:downloadCancelled = $false
$script:logAll = @()
$script:logFilter = 'all'
$script:lastUnhandledLog = [DateTime]::MinValue
$script:unhandledCount = 0
$script:lastTimer = ''
$script:searchMatches = @()
$script:repoCheckClient = $null
$script:repoCheckTasks = @()
$script:repoCheckStarted = $null
$script:repoCheckTimer = $null
$script:portwatchByRepo = @{}
$script:pwClient = $null
$script:pwStage = 0
$script:pwStarted = $null
$script:pwTasks = @()
$script:pwChecks = @()
$script:pwTimer = $null
$script:pwMods = @()
$script:pwModsUpdated = ''
$script:pwModsCacheTried = $false
$script:filterGpus = @()
$script:filterOs = @()
$script:deadReleaseHosts = @{}
$script:radicleApiBase = @{}
$script:radicleRepoCache = @{}
$script:radicleRefsCache = @{}
$script:radicleChangelogCache = @{}
$script:viseLatestInfo = $null
$script:viseLatestCheckedAt = [DateTime]::MinValue
$script:viseAutoJob = $null
$script:viseAutoTimer = $null
$script:viseUpdating = $false
$script:viseNotifiedVersion = ''

function Save-Config {
    try { $script:cfg | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $configPath -Encoding UTF8 } catch { }
}

if (Test-Path -LiteralPath $configPath) {
    try { $script:cfg = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json } catch { $script:cfg = $null }
}
if (-not $script:cfg -or -not $script:cfg.builds) {
    $script:cfg = [pscustomobject]@{
        language = 'it'; selectedBuild = 'larpcity'; launcherVersion = $script:appVersion
        launcherUpdateUrl = 'https://raw.githubusercontent.com/SpectreHertz/SpectreLauncherVI/main/launcher-version.json'
        gameDir = ''
        bcpackPath = ''
        telemetryEnabled = $true
        telemetryPosition = 'bottom-right'
        telemetryScale = 1.0
        speedometerEnabled = $true
        speedometerUnit = 'kmh'
        estatesModEnabled = $false
        modMenuEnabled = $false
        removedBuilds = [pscustomobject]@{}
        builds = [pscustomobject]@{
            larp = [pscustomobject]@{
                name='LARP'; repoUrl='https://github.com/iceboerg00/larp-amd'; repo='builds\larp'
                manifest='Cargo.toml'; exe='bin\larp.exe'; process='larp'; runtime='builds\larp'
                home='builds\larp'; cache='cache'; data='data'; buildInfo='builds\larp\build-info.txt'; launchMode='cmd'
                launchScript='series-s.cmd'; closeScript=''; updateRepo='iceboerg00/larp-amd'
                cargoPackage='apps\larp\Cargo.toml'; translate=$false; warm=$false; precompiled=$true
                console='series-s'; installer='larpamd'; forceFsr31=$true; preserveLaunch=$true; telemetry=$true
                gpuVendor='amd'; gpuSwitch=$false
            }
            larpcity = [pscustomobject]@{
                name='LarpCity'; repoUrl='https://github.com/larpcity/larp'; repo='run-larpcity'
                manifest='Cargo.toml'; exe='bin\larp.exe'; process='larp'; runtime='run-larpcity'
                home='run-larpcity'; cache='cache'; data='data'; buildInfo='build-info-larpcity.txt'; launchMode='cmd'
                launchScript='series-s.cmd'; closeScript=''; updateRepo='larpcity/larp'; repoHost='github.com'; releaseHost='github.com'
                cargoPackage='apps\larp\Cargo.toml'; translate=$false; warm=$false; precompiled=$true
                console='series-s'; installer='larpcity'; assetFilter='windows-amd'; forceFsr31=$false; preserveLaunch=$false
                telemetry=$true; channelSelect=$true; gpuVendor='amd'; gpuSwitch=$true; savesFrom='larp'; saveFamily='larp'
                gpuAssets=@{ amd='windows-amd'; nvidia='windows-nvidia' }
            }
            bogdy = [pscustomobject]@{
                name='Victory Bogdy'; repoUrl='https://git.victorybogdy.com/victory-bogdy/victory-bogdy'; repoHost='git.victorybogdy.com'; releaseHost='git.victorybogdy.com'; repo='run-bogdy'
                manifest=''; exe='victory-amd.exe'; process='victory-amd'; runtime=''
                home='run-bogdy'; cache='cache'; data='data'; buildInfo='build-info-bogdy.txt'; launchMode='exe'
                launchScript=''; closeScript=''; updateRepo='victory-bogdy/victory-bogdy'
                cargoPackage=''; translate=$false; warm=$false; precompiled=$true
                console='series-s'; installer='bogdy'; assetFilter='x86-64-v3'; launchArgs='run "{game}" --execute'
                envData=$true; telemetry=$true; channelSelect=$true; gpuVendor='amd'; gpuSwitch=$false; saveFamily='victory'
            }
            minixs = [pscustomobject]@{
                name='MiniXS'; repoUrl='https://github.com/Androtim/MiniXS'; repo='run-minixs'
                manifest=''; exe='MiniXS.exe'; process='MiniXS'; runtime='run-minixs'
                home='run-minixs'; cache='cache'; data='data'; buildInfo='build-info-minixs.txt'; launchMode='minixs'
                launchScript=''; closeScript=''; updateRepo='Androtim/MiniXS'
                cargoPackage=''; translate=$false; warm=$false; precompiled=$true
                console='series-s'; installer='minixs'; assetFilter='MiniXS.exe'; envData=$true
                telemetry=$false; channelSelect=$true; gpuVendor=''; gpuSwitch=$false; saveFamily='larp'
            }
            vodka = [pscustomobject]@{
                name='VODKA'; repoUrl='https://git.vodka.build/skuza/vodka'; repoHost='git.vodka.build'; releaseHost='git.vodka.build'; repo='run-vodka'
                manifest=''; exe='vodka.exe'; process='vodka'; runtime='run-vodka'
                home='run-vodka'; cache='cache'; data='data'; buildInfo='build-info-vodka.txt'; launchMode='vodka'
                launchScript=''; closeScript=''; updateRepo='skuza/vodka'
                cargoPackage=''; translate=$false; warm=$false; precompiled=$true
                console='series-s'; installer='vodka'; assetFilter='win64'; envData=$true
                telemetry=$false; channelSelect=$true; gpuVendor='nvidia'; gpuSwitch=$false; saveFamily='larp'; requiresGpu='nvidia'
                updatesDisabled=$true; updatesDisabledReason='projectClosed'
            }
            vodkardna = [pscustomobject]@{
                name='VODKA RDNA'; repoUrl='https://git.vodka.build/skuza/vodka'; repoHost='git.vodka.build'; releaseHost='git.vodka.build'; repo='run-vodka-rdna'
                manifest=''; exe='vodka.exe'; process='vodka'; runtime='run-vodka-rdna'
                home='run-vodka-rdna'; cache='cache'; data='data'; buildInfo='build-info-vodka-rdna.txt'; launchMode='vodka'
                launchScript=''; closeScript=''; updateRepo='skuza/vodka'
                cargoPackage=''; translate=$false; warm=$false; precompiled=$true
                console='series-s'; installer='vodka'; assetFilter='win64'; envData=$true
                telemetry=$false; channelSelect=$true; gpuVendor='amd'; gpuSwitch=$false; saveFamily='larp'; requiresGpu='amd'; savesFrom='larp'
                updatesDisabled=$true; updatesDisabledReason='projectClosed'
            }
            vodkacontinued = [pscustomobject]@{
                name='Vodka Continued'; repoUrl='https://codefloe.com/ClemEsBot1/vodka-continued'; repoHost='codefloe.com'; releaseHost='codefloe.com'; repo='run-vodka-continued'
                manifest=''; exe='vodka-continued.exe'; process='vodka-continued'; runtime='run-vodka-continued'
                home='run-vodka-continued'; cache='cache'; data='data'; buildInfo='build-info-vodka-continued.txt'; launchMode='vodka'
                launchScript=''; closeScript=''; updateRepo='ClemEsBot1/vodka-continued'
                cargoPackage=''; translate=$false; warm=$false; precompiled=$true
                console='series-s'; installer='vodka'; assetFilter='win64'; envData=$true
                telemetry=$false; channelSelect=$true; gpuVendor=''; gpuSwitch=$false; saveFamily='larp'; savesFrom='larp'
                gpuSupports=@('AMD','NVIDIA'); osSupports=@('Windows','Linux')
                portwatchId='vodka-continued'; portwatchRepo='codefloe.com/ClemEsBot1/vodka-continued'; portwatchScore=96.2; portwatchReached='playable'; portwatchTesters=83; portwatchRank=0
            }
        }
    }
    Save-Config
}
if (-not $script:cfg.PSObject.Properties['removedBuilds'] -or $null -eq $script:cfg.removedBuilds) {
    $script:cfg | Add-Member -NotePropertyName removedBuilds -NotePropertyValue ([pscustomobject]@{}) -Force
}
# Mod menu is a launcher-wide choice: one toggle covers every build, while the
# speedometer keeps working on builds where the menu hotkey is off.
if (-not $script:cfg.PSObject.Properties['modMenuEnabled']) {
    $legacyModMenu = $false
    foreach ($mp in @($script:cfg.builds.PSObject.Properties)) {
        $mb = $mp.Value
        if ($mb.PSObject.Properties['modMenu'] -and [bool]$mb.modMenu) { $legacyModMenu = $true }
        if ($legacyModMenu -or -not $mb.exe -or -not $mb.repo) { continue }
        try {
            $mbExeDir = Split-Path -Parent (Join-Path (Join-Path $root $mb.repo) ([string]$mb.exe))
            if ((Test-Path -LiteralPath (Join-Path $mbExeDir 'vise_core.dll')) -and (Test-Path -LiteralPath (Join-Path $mbExeDir 'scripts\spectre_menu.luau'))) { $legacyModMenu = $true }
        } catch { }
    }
    $script:cfg | Add-Member -NotePropertyName modMenuEnabled -NotePropertyValue $legacyModMenu -Force
}
# Projects that moved off their old (blocked) GitHub repos: drop stale removal records so they are restored on the new hosts.
try {
    $legacyMovedRepos = @{
        vodka = @('skuza-oss/vodka')
        vodkardna = @('VGLALALA/vodka-rdna')
        bogdy = @('ByBogdy/victory-bogdy')
    }
    foreach ($mvId in @($legacyMovedRepos.Keys)) {
        $rmProp = $script:cfg.removedBuilds.PSObject.Properties[$mvId]
        if ($rmProp -and $rmProp.Value -and (@($legacyMovedRepos[$mvId]) -contains ([string]$rmProp.Value.repo))) {
            $script:cfg.removedBuilds.PSObject.Properties.Remove($mvId)
        }
    }
} catch { }
$removedIdsInit = @()
try { $removedIdsInit = @($script:cfg.removedBuilds.PSObject.Properties.Name) } catch { }
if (-not $script:cfg.builds.larp -and ($removedIdsInit -notcontains 'larp')) { $script:cfg.builds | Add-Member -NotePropertyName larp -NotePropertyValue ([pscustomobject]@{ name='LARP'; repo='builds\larp'; manifest='Cargo.toml'; exe='bin\larp.exe'; process='larp'; runtime='builds\larp'; home='builds\larp'; cache='cache'; data='data'; buildInfo='builds\larp\build-info.txt'; launchMode='cmd'; launchScript='series-s.cmd'; closeScript=''; updateRepo='iceboerg00/larp-amd'; cargoPackage='apps\larp\Cargo.toml'; translate=$false; warm=$false; precompiled=$true }) -Force }
if (-not $script:cfg.builds.larpcity -and ($removedIdsInit -notcontains 'larpcity')) { $script:cfg.builds | Add-Member -NotePropertyName larpcity -NotePropertyValue ([pscustomobject]@{ name='LarpCity'; repoUrl='https://github.com/larpcity/larp'; repoHost='github.com'; releaseHost='github.com'; repo='run-larpcity'; manifest='Cargo.toml'; exe='bin\larp.exe'; process='larp'; runtime='run-larpcity'; home='run-larpcity'; cache='cache'; data='data'; buildInfo='build-info-larpcity.txt'; launchMode='cmd'; launchScript='series-s.cmd'; closeScript=''; updateRepo='larpcity/larp'; cargoPackage='apps\larp\Cargo.toml'; translate=$false; warm=$false; precompiled=$true; console='series-s'; installer='larpcity'; assetFilter='windows-amd'; preserveLaunch=$false; telemetry=$true; channelSelect=$true; gpuVendor='amd'; gpuSwitch=$true; savesFrom='larp' }) -Force }
if (-not $script:cfg.builds.bogdy -and ($removedIdsInit -notcontains 'bogdy')) { $script:cfg.builds | Add-Member -NotePropertyName bogdy -NotePropertyValue ([pscustomobject]@{ name='Victory Bogdy'; repoUrl='https://git.victorybogdy.com/victory-bogdy/victory-bogdy'; repoHost='git.victorybogdy.com'; releaseHost='git.victorybogdy.com'; repo='run-bogdy'; manifest=''; exe='victory-amd.exe'; process='victory-amd'; home='run-bogdy'; cache='cache'; data='data'; buildInfo='build-info-bogdy.txt'; launchMode='exe'; launchScript=''; closeScript=''; updateRepo='victory-bogdy/victory-bogdy'; cargoPackage=''; translate=$false; warm=$false; precompiled=$true; console='series-s'; installer='bogdy'; assetFilter='x86-64-v3'; launchArgs='run "{game}" --execute'; envData=$true; telemetry=$true; channelSelect=$true; gpuVendor='amd'; gpuSwitch=$false; saveFamily='victory' }) -Force }
if (-not $script:cfg.builds.minixs -and ($removedIdsInit -notcontains 'minixs')) { $script:cfg.builds | Add-Member -NotePropertyName minixs -NotePropertyValue ([pscustomobject]@{ name='MiniXS'; repoUrl='https://github.com/Androtim/MiniXS'; repo='run-minixs'; manifest=''; exe='MiniXS.exe'; process='MiniXS'; runtime='run-minixs'; home='run-minixs'; cache='cache'; data='data'; buildInfo='build-info-minixs.txt'; launchMode='minixs'; launchScript=''; closeScript=''; updateRepo='Androtim/MiniXS'; cargoPackage=''; translate=$false; warm=$false; precompiled=$true; console='series-s'; installer='minixs'; assetFilter='MiniXS.exe'; envData=$true; telemetry=$false; channelSelect=$true; gpuVendor=''; gpuSwitch=$false; saveFamily='larp' }) -Force }
if (-not $script:cfg.builds.vodka -and ($removedIdsInit -notcontains 'vodka')) { $script:cfg.builds | Add-Member -NotePropertyName vodka -NotePropertyValue ([pscustomobject]@{ name='VODKA'; repoUrl='https://git.vodka.build/skuza/vodka'; repoHost='git.vodka.build'; releaseHost='git.vodka.build'; repo='run-vodka'; manifest=''; exe='vodka.exe'; process='vodka'; runtime='run-vodka'; home='run-vodka'; cache='cache'; data='data'; buildInfo='build-info-vodka.txt'; launchMode='vodka'; launchScript=''; closeScript=''; updateRepo='skuza/vodka'; cargoPackage=''; translate=$false; warm=$false; precompiled=$true; console='series-s'; installer='vodka'; assetFilter='win64'; envData=$true; telemetry=$false; channelSelect=$true; gpuVendor='nvidia'; gpuSwitch=$false; saveFamily='larp'; requiresGpu='nvidia' }) -Force }
if (-not $script:cfg.builds.vodkardna -and ($removedIdsInit -notcontains 'vodkardna')) { $script:cfg.builds | Add-Member -NotePropertyName vodkardna -NotePropertyValue ([pscustomobject]@{ name='VODKA RDNA'; repoUrl='https://git.vodka.build/skuza/vodka'; repoHost='git.vodka.build'; releaseHost='git.vodka.build'; repo='run-vodka-rdna'; manifest=''; exe='vodka.exe'; process='vodka'; runtime='run-vodka-rdna'; home='run-vodka-rdna'; cache='cache'; data='data'; buildInfo='build-info-vodka-rdna.txt'; launchMode='vodka'; launchScript=''; closeScript=''; updateRepo='skuza/vodka'; cargoPackage=''; translate=$false; warm=$false; precompiled=$true; console='series-s'; installer='vodka'; assetFilter='win64'; envData=$true; telemetry=$false; channelSelect=$true; gpuVendor='amd'; gpuSwitch=$false; saveFamily='larp'; requiresGpu='amd'; savesFrom='larp' }) -Force }
if (-not $script:cfg.builds.vodkacontinued -and ($removedIdsInit -notcontains 'vodkacontinued')) { $script:cfg.builds | Add-Member -NotePropertyName vodkacontinued -NotePropertyValue ([pscustomobject]@{ name='Vodka Continued'; repoUrl='https://codefloe.com/ClemEsBot1/vodka-continued'; repoHost='codefloe.com'; releaseHost='codefloe.com'; repo='run-vodka-continued'; manifest=''; exe='vodka-continued.exe'; process='vodka-continued'; runtime='run-vodka-continued'; home='run-vodka-continued'; cache='cache'; data='data'; buildInfo='build-info-vodka-continued.txt'; launchMode='vodka'; launchScript=''; closeScript=''; updateRepo='ClemEsBot1/vodka-continued'; cargoPackage=''; translate=$false; warm=$false; precompiled=$true; console='series-s'; installer='vodka'; assetFilter='win64'; envData=$true; telemetry=$false; channelSelect=$true; gpuVendor=''; gpuSwitch=$false; saveFamily='larp'; savesFrom='larp'; gpuSupports=@('AMD','NVIDIA'); osSupports=@('Windows','Linux'); portwatchId='vodka-continued'; portwatchRepo='codefloe.com/ClemEsBot1/vodka-continued'; portwatchScore=96.2; portwatchReached='playable'; portwatchTesters=83; portwatchRank=0 }) -Force }
# VODKA and VODKA RDNA have shut down: keep them usable, but disable update checks and automatic updates.
foreach ($voffId in @('vodka', 'vodkardna')) {
    $voff = $script:cfg.builds.$voffId
    if ($voff) {
        $voff | Add-Member -NotePropertyName updatesDisabled -NotePropertyValue $true -Force
        $voff | Add-Member -NotePropertyName updatesDisabledReason -NotePropertyValue 'projectClosed' -Force
    }
}
# LarpCity is back on GitHub (releases and commits); migrate old Gitea configs.
$lc = $script:cfg.builds.larpcity
if ($lc) {
    if (-not $lc.PSObject.Properties['repoHost'] -or [string]$lc.repoHost -match '(?i)git\.larpcity\.xyz') {
        $lc | Add-Member -NotePropertyName repoHost -NotePropertyValue 'github.com' -Force
    }
    if (-not $lc.PSObject.Properties['releaseHost'] -or [string]$lc.releaseHost -match '(?i)git\.larpcity\.xyz') {
        $lc | Add-Member -NotePropertyName releaseHost -NotePropertyValue 'github.com' -Force
    }
    if (-not $lc.PSObject.Properties['repoUrl'] -or [string]$lc.repoUrl -match '(?i)git\.larpcity\.xyz') {
        $lc | Add-Member -NotePropertyName repoUrl -NotePropertyValue 'https://github.com/larpcity/larp' -Force
    }
    if (-not $lc.PSObject.Properties['updateRepo']) { $lc | Add-Member -NotePropertyName updateRepo -NotePropertyValue 'larpcity/larp' -Force }
}
# Moved projects: keep existing builds aligned to their new Gitea hosts.
foreach ($mv in @(
    @{ id='bogdy'; url='https://git.victorybogdy.com/victory-bogdy/victory-bogdy'; host='git.victorybogdy.com'; repo='victory-bogdy/victory-bogdy' },
    @{ id='vodka'; url='https://git.vodka.build/skuza/vodka'; host='git.vodka.build'; repo='skuza/vodka' },
    @{ id='vodkardna'; url='https://git.vodka.build/skuza/vodka'; host='git.vodka.build'; repo='skuza/vodka' }
)) {
    $bld = $script:cfg.builds.($mv.id)
    if (-not $bld) { continue }
    $oldRepo = [string]$bld.updateRepo
    $oldHost = [string]$bld.repoHost
    $oldReleaseHost = [string]$bld.releaseHost
    if (($oldRepo -ne $mv.repo) -or ($oldHost -ne $mv.host) -or ($oldReleaseHost -ne $mv.host) -or ([string]$bld.repoUrl -match '(?i)github\.com')) {
        $bld | Add-Member -NotePropertyName updateRepo -NotePropertyValue $mv.repo -Force
        $bld | Add-Member -NotePropertyName repoUrl -NotePropertyValue $mv.url -Force
        $bld | Add-Member -NotePropertyName repoHost -NotePropertyValue $mv.host -Force
        $bld | Add-Member -NotePropertyName releaseHost -NotePropertyValue $mv.host -Force
        if ($mv.id -in @('vodka', 'vodkardna')) {
            $bld | Add-Member -NotePropertyName sourceRepo -NotePropertyValue $mv.url -Force
        }
    }
}
$buildProps = @{
    larp = @{ installer = 'larpamd'; forceFsr31 = $true; preserveLaunch = $true; telemetry = $true; gpuVendor = 'amd'; gpuSwitch = $false; saveFamily = 'larp'; sourceRepo = 'https://github.com/iceboerg00/larp-amd'; sourceDir = 'sources\larp'; sourceManifest = 'Cargo.toml'; sourceBin = 'larp'; sourceOutput = 'target\release\larp.exe' }
    larpcity = @{ installer = 'larpcity'; assetFilter = 'windows-amd'; preserveLaunch = $false; telemetry = $true; channelSelect = $true; envData = $true; gpuVendor = 'amd'; gpuSwitch = $true; savesFrom = 'larp'; saveFamily = 'larp'; repoHost = 'github.com'; releaseHost = 'github.com'; gpuAssets = @{ amd = 'windows-amd'; nvidia = 'windows-nvidia' }; sourceRepo = 'https://github.com/larpcity/larp'; sourceDir = 'sources\larpcity'; sourceManifest = 'Cargo.toml'; sourceBin = 'larp'; sourceOutput = 'target\release\larp.exe' }
    bogdy = @{ installer = 'bogdy'; assetFilter = 'x86-64-v3'; launchArgs = 'run "{game}" --execute'; envData = $true; telemetry = $true; channelSelect = $true; gpuVendor = 'amd'; gpuSwitch = $false; saveFamily = 'victory'; repoHost = 'git.victorybogdy.com'; releaseHost = 'git.victorybogdy.com'; updateRepo = 'victory-bogdy/victory-bogdy'; repoUrl = 'https://git.victorybogdy.com/victory-bogdy/victory-bogdy'; sourceRepo = 'https://git.victorybogdy.com/victory-bogdy/victory-bogdy'; sourceDir = 'sources\bogdy'; sourceManifest = 'runtime\Cargo.toml'; sourceBin = 'victory-amd'; sourceOutput = 'runtime\target\release\victory-amd.exe'; sourceLocked = $true; radicleRepo = 'rad:zAcnoYcDAjaT2pVwiEwrtdHZ2DRk' }
    minixs = @{ installer = 'minixs'; assetFilter = 'MiniXS.exe'; telemetry = $false; channelSelect = $true; gpuVendor = ''; gpuSwitch = $false; saveFamily = 'larp'; sourceRepo = 'https://github.com/Androtim/MiniXS'; sourceDir = 'sources\minixs'; sourceManifest = 'Cargo.toml'; sourceBin = 'MiniXS'; sourceOutput = 'target\release\MiniXS.exe' }
    vodka = @{ installer = 'vodka'; assetFilter = 'win64'; telemetry = $false; channelSelect = $true; gpuVendor = 'nvidia'; gpuSwitch = $false; saveFamily = 'larp'; requiresGpu = 'nvidia'; updatesDisabled = $true; updatesDisabledReason = 'projectClosed'; repoHost = 'git.vodka.build'; releaseHost = 'git.vodka.build'; updateRepo = 'skuza/vodka'; repoUrl = 'https://git.vodka.build/skuza/vodka'; sourceRepo = 'https://git.vodka.build/skuza/vodka'; sourceDir = 'sources\vodka'; sourceManifest = 'Cargo.toml'; sourceBin = 'vodka'; sourceOutput = 'target\release\vodka.exe' }
    vodkacontinued = @{ installer = 'vodka'; assetFilter = 'win64'; envData = $true; telemetry = $false; channelSelect = $true; gpuVendor = ''; gpuSwitch = $false; saveFamily = 'larp'; savesFrom = 'larp'; repoHost = 'codefloe.com'; releaseHost = 'codefloe.com'; repoUrl = 'https://codefloe.com/ClemEsBot1/vodka-continued'; updateRepo = 'ClemEsBot1/vodka-continued'; gpuSupports = @('AMD', 'NVIDIA'); osSupports = @('Windows', 'Linux') }
    vodkardna = @{ installer = 'vodka'; assetFilter = 'win64'; telemetry = $false; channelSelect = $true; gpuVendor = 'amd'; gpuSwitch = $false; saveFamily = 'larp'; requiresGpu = 'amd'; savesFrom = 'larp'; updatesDisabled = $true; updatesDisabledReason = 'projectClosed'; repoHost = 'git.vodka.build'; releaseHost = 'git.vodka.build'; updateRepo = 'skuza/vodka'; repoUrl = 'https://git.vodka.build/skuza/vodka'; sourceRepo = 'https://git.vodka.build/skuza/vodka'; sourceDir = 'sources\vodka-rdna'; sourceManifest = 'Cargo.toml'; sourceBin = 'vodka'; sourceOutput = 'target\release\vodka.exe' }
}
foreach ($bid in $buildProps.Keys) {
    $bb = $script:cfg.builds.$bid
    if (-not $bb) { continue }
    foreach ($pk in $buildProps[$bid].Keys) {
        if (-not $bb.PSObject.Properties[$pk]) { $bb | Add-Member -NotePropertyName $pk -NotePropertyValue $buildProps[$bid][$pk] -Force }
    }
    if ([string]$bb.name -match ' \(AMD\)$') { $bb.name = ([string]$bb.name -replace ' \(AMD\)$', '') }
    # LarpCity: riallinea percorsi/filtro al vendor corrente.
    if ($bid -eq 'larpcity') {
        if ([string]$bb.gpuVendor -eq 'nvidia') {
            $bb.repo = 'run-larpcity-nvidia'; $bb.runtime = 'run-larpcity-nvidia'; $bb.home = 'run-larpcity-nvidia'
            $bb.buildInfo = 'build-info-larpcity-nvidia.txt'; $bb.assetFilter = 'windows-nvidia'
        } else {
            $bb.repo = 'run-larpcity'; $bb.runtime = 'run-larpcity'; $bb.home = 'run-larpcity'
            $bb.buildInfo = 'build-info-larpcity.txt'; $bb.assetFilter = 'windows-amd'
        }
    }
}
# ReVIctory is abandoned: remove it from existing configs.
if ($script:cfg.builds.PSObject.Properties['revictory']) {
    $script:cfg.builds.PSObject.Properties.Remove('revictory')
    if ([string]$script:cfg.selectedBuild -eq 'revictory') { $script:cfg.selectedBuild = 'larpcity' }
}
$lp = $script:cfg.builds.larp
if ($lp -and [string]$lp.sourceDir -eq 'forks-esterni\larp-amd') { $lp.sourceDir = 'sources\larp' }
if (-not $script:cfg.PSObject.Properties['bcpackPath']) { $script:cfg | Add-Member -NotePropertyName bcpackPath -NotePropertyValue '' -Force }
if (-not $script:cfg.PSObject.Properties['telemetryEnabled']) { $script:cfg | Add-Member -NotePropertyName telemetryEnabled -NotePropertyValue $true -Force }
if (-not $script:cfg.PSObject.Properties['telemetryPosition']) { $script:cfg | Add-Member -NotePropertyName telemetryPosition -NotePropertyValue 'bottom-right' -Force }
if (-not $script:cfg.PSObject.Properties['telemetryScale']) { $script:cfg | Add-Member -NotePropertyName telemetryScale -NotePropertyValue 1.0 -Force }
if (-not $script:cfg.PSObject.Properties['speedometerEnabled']) { $script:cfg | Add-Member -NotePropertyName speedometerEnabled -NotePropertyValue $true -Force }
if (-not $script:cfg.PSObject.Properties['speedometerUnit']) { $script:cfg | Add-Member -NotePropertyName speedometerUnit -NotePropertyValue 'kmh' -Force }
if ([string]$script:cfg.speedometerUnit -notin @('kmh', 'mph')) { $script:cfg | Add-Member -NotePropertyName speedometerUnit -NotePropertyValue 'kmh' -Force }
if (-not $script:cfg.PSObject.Properties['estatesModEnabled']) { $script:cfg | Add-Member -NotePropertyName estatesModEnabled -NotePropertyValue $false -Force }
Save-Config

$script:lang = [string]$script:cfg.language
if ($script:lang -notin @('it','en')) { $script:lang = 'it' }
$script:buildId = [string]$script:cfg.selectedBuild
$names = @($script:cfg.builds.PSObject.Properties.Name)
if ($names -notcontains $script:buildId) {
    $prefIds = @('vodkardna', 'vodkacontinued', 'vodka', 'larpcity', 'larp', 'bogdy', 'minixs')
    $picked = ''
    foreach ($pid in $prefIds) { if ($names -contains $pid) { $picked = $pid; break } }
    if (-not $picked -and $names.Count -gt 0) { $picked = [string]$names[0] }
    $script:buildId = $picked
    $script:cfg.selectedBuild = $picked
}

# Il codice e' la fonte della versione: allinea un config rimasto indietro dopo un update.
try {
    $cfgVer = ([string]$script:cfg.launcherVersion).TrimStart('v', 'V')
    $needSync = -not $cfgVer
    if ($cfgVer) { $needSync = ([version]$cfgVer -lt [version]$script:appVersion) }
    if ($needSync) { $script:cfg.launcherVersion = $script:appVersion; Save-Config }
} catch { }

$script:lang = if ($script:cfg -and [string]$script:cfg.language -eq 'en') { 'en' } else { 'it' }
$script:bootTexts = @{
    it = @{ starting='Avvio in corso...'; start='Avvio...'; ui='Carico interfaccia...'; prepare='Preparo interfaccia...'; builds='Carico build...'; settings='Carico impostazioni...'; almost='Quasi pronto...'; ready='Pronto' }
    en = @{ starting='Starting...'; start='Starting...'; ui='Loading interface...'; prepare='Preparing interface...'; builds='Loading builds...'; settings='Loading settings...'; almost='Almost ready...'; ready='Ready' }
}
$script:bootText = $script:bootTexts[$script:lang]

# ----- Splash pre-avvio -----
$script:splash = New-Object System.Windows.Window
$script:splash.Title = 'Spectre Launcher VI'
$script:splash.Width = 480
$script:splash.Height = 260
$script:splash.WindowStyle = 'None'
$script:splash.AllowsTransparency = $true
$script:splash.Background = [System.Windows.Media.Brushes]::Transparent
$script:splash.WindowStartupLocation = 'CenterScreen'
$script:splash.Topmost = $true
$script:splash.ShowInTaskbar = $false
$script:splash.ResizeMode = 'NoResize'
$splashBorder = New-Object System.Windows.Controls.Border
$splashBorder.CornerRadius = '16'
$splashBorder.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#44FFFFFF')
$splashBorder.BorderThickness = '1'
$sbg = New-Object System.Windows.Media.LinearGradientBrush
$sbg.StartPoint = New-Object System.Windows.Point(0, 0)
$sbg.EndPoint = New-Object System.Windows.Point(1, 1)
$sbg.GradientStops.Add((New-Object System.Windows.Media.GradientStop([System.Windows.Media.ColorConverter]::ConvertFromString('#1B1730'), 0)))
$sbg.GradientStops.Add((New-Object System.Windows.Media.GradientStop([System.Windows.Media.ColorConverter]::ConvertFromString('#0B0A14'), 1)))
$splashBorder.Background = $sbg
$shadow = New-Object System.Windows.Media.Effects.DropShadowEffect
$shadow.Color = [System.Windows.Media.Colors]::Black
$shadow.BlurRadius = 28
$shadow.ShadowDepth = 0
$shadow.Opacity = 0.55
$splashBorder.Effect = $shadow
$splashStack = New-Object System.Windows.Controls.StackPanel
$splashStack.Margin = '30,26,30,22'
$titleRow = New-Object System.Windows.Controls.StackPanel
$titleRow.Orientation = 'Horizontal'
foreach ($part in @(@('SPECTRE', '#FFFFFF'), @(' LAUNCHER ', '#FF3D8B'), @('VI', '#FFB15C'))) {
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $part[0]
    $tb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString($part[1])
    $tb.FontFamily = 'Segoe UI'
    $tb.FontSize = 26
    $tb.FontWeight = 'Bold'
    [void]$titleRow.Children.Add($tb)
}
$sub = New-Object System.Windows.Controls.TextBlock
$sub.Text = $script:bootText.starting
$sub.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
$sub.FontFamily = 'Segoe UI'
$sub.FontSize = 12
$sub.Margin = '0,8,0,22'
$track = New-Object System.Windows.Controls.Border
$track.Width = 400
$track.Height = 6
$track.CornerRadius = '3'
$track.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#33FFFFFF')
$bar = New-Object System.Windows.Controls.Border
$bar.Width = 0
$bar.Height = 6
$bar.CornerRadius = '3'
$bar.HorizontalAlignment = 'Left'
$bar.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FF3D8B')
$track.Child = $bar
$status = New-Object System.Windows.Controls.TextBlock
$status.Text = ''
$status.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CFCBE6')
$status.FontFamily = 'Segoe UI'
$status.FontSize = 11
$status.Margin = '0,10,0,0'
$ver = New-Object System.Windows.Controls.TextBlock
$ver.Text = 'v' + $script:appVersion
$ver.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6F6A8A')
$ver.FontFamily = 'Consolas'
$ver.FontSize = 10
$ver.HorizontalAlignment = 'Right'
$ver.Margin = '0,20,0,0'
[void]$splashStack.Children.Add($titleRow)
[void]$splashStack.Children.Add($sub)
[void]$splashStack.Children.Add($track)
[void]$splashStack.Children.Add($status)
[void]$splashStack.Children.Add($ver)
$splashBorder.Child = $splashStack
$script:splash.Content = $splashBorder
$script:splashBar = $bar
$script:splashStatus = $status
function Update-Splash([int]$pct, [string]$text) {
    try {
        $script:splashBar.Width = [Math]::Max(0, [Math]::Min(400, 400 * $pct / 100))
        $script:splashStatus.Text = $text
        $script:splash.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::Render)
    } catch { }
}
function Close-Splash { try { $script:splash.Close() } catch { } }
$script:splash.Show()
$script:splash.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::Render)
Update-Splash 8 $script:bootText.start
Start-Sleep -Milliseconds 250
Update-Splash 20 $script:bootText.ui
Start-Sleep -Milliseconds 500

$win = [Windows.Markup.XamlReader]::Parse((Get-Content -LiteralPath $xamlPath -Raw))
Update-Splash 45 $script:bootText.prepare
$bgCandidates = @(
    (Join-Path $root 'assets\background.jpg'),
    (Join-Path $root 'builds\revictory\apps\victory\assets\background.jpg'),
    (Join-Path $root 'forks-esterni\ReVIctory\apps\victory\assets\background.jpg')
)
$bgPath = $bgCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if ($bgPath -and (Test-Path -LiteralPath $bgPath)) {
    try {
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit(); $bmp.UriSource = [Uri]::new($bgPath)
        $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bmp.EndInit()
        $brush = New-Object System.Windows.Media.ImageBrush
        $brush.ImageSource = $bmp
        $brush.Stretch = [System.Windows.Media.Stretch]::UniformToFill
        $win.FindName('BgBorder').Background = $brush
    } catch { }
} else {
    try {
        $bg = New-Object System.Windows.Media.LinearGradientBrush
        $bg.StartPoint = New-Object System.Windows.Point(0, 0)
        $bg.EndPoint = New-Object System.Windows.Point(1, 1)
        $bg.GradientStops.Add((New-Object System.Windows.Media.GradientStop([System.Windows.Media.ColorConverter]::ConvertFromString('#1B1730'), 0)))
        $bg.GradientStops.Add((New-Object System.Windows.Media.GradientStop([System.Windows.Media.ColorConverter]::ConvertFromString('#0B0A14'), 1)))
        $win.FindName('BgBorder').Background = $bg
    } catch { }
}
if (Test-Path -LiteralPath $icoPath) {
    try {
        $dec = [System.Windows.Media.Imaging.BitmapDecoder]::Create([Uri]::new($icoPath), [System.Windows.Media.Imaging.BitmapCreateOptions]::None, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
        $win.Icon = $dec.Frames[0]
    } catch { }
}

$ui = @{}
foreach ($n in @('Header','DragHandle','BtnMin','BtnX','BtnSettings','BtnLangIt','BtnLangEn','BtnNavHome','BtnNavBuild','BtnNavCustom','BtnNavLaunch','BtnNavOptimize','BtnNavServers','BtnNavMods','BtnNavOverlay','BtnNavSaves','BtnNavUpdates','BtnNavPipes','BtnNavPatch','BtnNavLauncher','TxtBuildName','TxtBuildState','TxtGame','TxtVersion','PageHome','PageBuild','PageCustom','PageLaunch','PageOptimize','PageServers','PageMods','PageOverlay','PageSaves','PageUpdates','PagePipes','PagePatch','PageLauncher','PageSettings','BtnPlay','BtnClose','BtnQuickSetup','BtnHomeBuild','BtnHomeLaunch','BtnGuide','TxtSearch','TxtSearchHint','BtnSearchClear','PnlSearchResults','PnlSearchList','TxtHomeBuild','TxtHomeGame','TxtHomeCache','TxtHomeBackup','BtnBuildRevi','BtnBuildLarp','LstDefaultBuilds','TxtBuildFilterCount','BtnFilterAmd','BtnFilterNvidia','BtnFilterIntel','BtnFilterWindows','BtnFilterLinux','BtnFilterAll','TxtBuildDetails','BtnBuildCheck','BtnBuildCompile','BtnBuildFolder','BtnBuildInstall','BtnManageCustom','BtnCheckUpdates','BtnCheckCommits','BtnInstallCommits','TxtCommitStatus','BtnUpdateAll','BtnBackup','BtnTranslate','BtnWarm','BtnRebuild','BtnClear','BtnPaging','TxtPagingStatus','BtnDefender','TxtLauncherVersion','BtnLauncherUpdate','TxtLauncherUpdateStatus','BtnLauncherFolder','BtnOpenLogs','BtnExportDiagnostics','BtnManualUpdate','CmbLogFilter','TxtGamePath','BtnBrowseGame','BtnSaveSettings','TxtBcpackPath','BtnBrowseBcpack','BtnClearBcpack','ChkTelemetry','CmbTelemetryPos','CmbTelemetryScale','ChkSpeedometer','CmbSpeedUnit','ChkModMenu','TxtModMenuStatus','TxtSettingsInfo','BtnSettingsUpdate','TxtCustomUrl','BtnCustomAdd','BtnCustomAddZip','BtnCustomExe','BtnCustomDelete','BtnImportDlls','CmbChannel','CmbChannelCustom','CmbVersion','CmbVersionCustom','CmbConsole','CmbGpu','TxtReleaseUrl','BtnInstallRelease','LstCustomBuilds','TxtCustomStatus','TxtSaveImport','BtnSaveImport','BtnSaveExport','BtnRestoreBackup','BtnSaveFolder','TxtSavesStatus','CmbBackup','TxtSaveMission','TxtSaveTime','ImgJason','TxtAvatarJason','ImgLucia','TxtAvatarLucia','PnlLaunchOptions','PnlLaunchPresets','TxtExtraArgsLabel','TxtExtraArgs','BtnLaunchOptionsSave','BtnLaunchOptionsReset','BtnPresetStable','BtnPresetPerformance','BtnPresetQuality','TxtLaunchOptionsStatus','TxtOptimizeBuild','TxtOptimizeSupport','PnlOptimize','BtnOptimizeRecommended','BtnOptimizePerformance','BtnOptimizeSave','BtnOptimizeReset','TxtOptimizeMods','BtnOptimizeModsOpen','BtnOptimizeModsRefresh','TxtOptimizeModsList','TxtOptimizeStatus','BtnModsRefresh','BtnModsFolder','TxtModsSearch','CmbModsCategory','ChkModsCompatible','PnlMods','TxtModsStatus','BtnServersRefresh','BtnServersSite','TxtServersApp','TxtServersSearch','PnlServers','TxtServersStatus','ToastStack','ModalHost','ModalCard','ModalContent','PageScroll','Bar','Log')) {
    $ui[$n] = $win.FindName($n)
}

$script:i18n = @{
    it = @{
        'app.title'='Spectre Launcher VI'
        'common.yes'='Sì'; 'common.no'='No'; 'common.cancel'='Annulla'; 'common.ok'='OK'
        'header.drag'='Trascina per spostare'
        'nav.home'='Home'; 'nav.build'='Build'; 'nav.custom'='Build custom'; 'nav.launch'='Opzioni avvio'; 'nav.optimize'='Ottimizzazione Build'; 'nav.mods'='Mods'; 'nav.saves'='Salvataggi'; 'nav.updates'='Aggiornamenti'; 'nav.pipes'='Pipelines e Shader'; 'nav.patch'='Patch'; 'nav.launcher'='Launcher'
        'home.title'='Avvia'; 'home.subtitle'='La build selezionata e'' pronta. Backup salvataggi e controllo aggiornamenti inclusi.'
        'home.play'='AVVIA GIOCO'; 'home.playDesc'='Avvia la build selezionata. Se il gioco e'' aperto, chiudilo prima.'
        'home.quickSetup'='Setup consigliato'; 'home.quickSetupDesc'='Rileva GPU e BCPack, seleziona LarpCity AMD/NVIDIA e prepara la build.'
        'msg.quickSetupDone'='Setup: {0}. BCPack: {1}.'; 'msg.quickSetupBcpackFound'='trovato'; 'msg.quickSetupBcpackNotSet'='non impostato'
        'msg.quickSetupInstall'='Installare/aggiornare {0} ora?'; 'msg.gpuUnknown'='GPU non riconosciuta'
        'build.updateAvailable'='{0}: nuova release {1} disponibile.'
        'confirm.restoreBackup'='Ripristinare il backup piu recente di {0}? I salvataggi attuali verranno prima copiati in backups.'
        'msg.restoreDone'='Backup ripristinato per {0}.'; 'msg.noBackup'='Nessun backup trovato per {0}.'
        'home.close'='CHIUDI GIOCO'; 'home.closeDesc'='Chiude il gioco in modo sicuro (salva le pipeline).'
        'home.buildLabel'='Build'; 'home.gameLabel'='Gioco'; 'home.cacheLabel'='Cache'; 'home.backupLabel'='Backup'
        'build.title'='Seleziona build'; 'build.subtitle'='Scegli quale compatibilita'' usare. Il controllo aggiornamenti segue la build selezionata.'

        'build.minixsDesc'='Runtime minimale AMD/NVIDIA, pensato per VRAM e RAM basse. Release da Androtim/MiniXS.'
        'build.vodkaDesc'='Runtime VODKA (solo NVIDIA), orientato alle prestazioni. Release da git.vodka.build/skuza/vodka.'
        'build.vodkardnaDesc'='VODKA con supporto AMD RDNA 2/3/4 sperimentale, con le ottimizzazioni di VODKA. Release da git.vodka.build/skuza/vodka.'
        'build.vodkacontinuedDesc'='Vodka Continued: fork mantenuto di VODKA con meno memoria e freeze, launcher nuovo, FSR/DLSS/XeSS e frame generation. Download e aggiornamenti da Codefloe con mirror GTA Hub.'
        'build.larp'='LARP (AMD)'; 'build.larpDesc'='Fork community per AMD. Aggiornamenti da iceboerg00/larp-amd. Richiede il runtime LARP.'
        'build.larpcity'='LarpCity'; 'build.larpcityDesc'='LarpCity per Windows: release stabile o pre-release/RC, con selettore AMD/NVIDIA.'
        'build.bogdy'='Victory Bogdy'; 'build.bogdyDesc'='BY BOGDY AMD: release stabile o pre-release da git.victorybogdy.com/victory-bogdy/victory-bogdy.'
        'build.update'='Aggiorna build'; 'build.manageCustom'='Build custom'
        'build.customUrl'='URL GitHub o ZIP locale'
        'build.check'='Controlla aggiornamenti build'; 'build.compile'='Compila'; 'build.folder'='Apri cartella'
        'build.install'='Installa runtime LARP'; 'build.installDesc'='Scarica e installa la release selezionata (stabile o pre-release) preservando salvataggi, cache e impostazioni.'
        'build.customTitle'='Build custom'; 'build.customDesc'='Aggiungi un fork da GitHub: il launcher clona, rileva, compila e prepara cache/data. La build resta nella lista finche'' non la elimini.'
        'build.customAdd'='Aggiungi build'; 'build.customExe'='Imposta exe'; 'build.customDelete'='Elimina'; 'build.customEmpty'='Nessuna build custom.'
        'build.customCount'='{0} build custom.'
        'build.customAddZip'='Aggiungi da ZIP'
        'msg.customZipPick'='Scegli il file ZIP della build'
        'msg.customZipInvalid'='Lo ZIP non contiene un Cargo.toml ne'' un eseguibile.'
        'build.importDlls'='Importa DLL FSR/DLSS'
        'build.channel'='Canale:'; 'build.channelStable'='Stabile (stable)'; 'build.channelPre'='Pre-release / RC'
        'build.version'='Versione:'; 'build.versionAuto'='Auto (ultima)'
        'build.convertGpu'='Cambia variante GPU'; 'build.convertGpuDesc'='Scarica la variante AMD/NVIDIA della stessa release e sostituisce solo il runtime, mantenendo salvataggi, cache e impostazioni. Funziona solo se la release pubblica entrambe le varianti.'
        'build.console'='Avvio:'; 'build.consoleS'='Series S'; 'build.consoleX'='Series X'
        'build.gpu'='GPU:'
        'build.gpuSwitchDesc'='Cambia variante AMD/NVIDIA. Se la variante non è installata, il launcher chiede di scaricarla (salvataggi e cache restano).'
        'build.releaseLink'='Link release/tag (facoltativo):'
        'build.installRelease'='Installa release da link'
        'msg.releaseOnlyCustom'='Seleziona una build custom.'
        'msg.releaseUrlInvalid'='Link release/tag non valido. Es: https://github.com/larpcity/larp/releases/tag/v1.2.6-rc.1 oppure solo il tag.'
        'msg.releaseRepoMismatch'='Il link e'' per {0}, ma la build usa {1}. Continuare comunque?'
        'msg.releaseInstallFail'='Installazione release non riuscita: '
        'msg.dllNotLarp'='Questa build non e'' LARP: le DLL FSR/DLSS si applicano alle build LARP/LarpCity.'
        'msg.dllManaged'='La build LARP gestita ha gia'' le DLL. Usa "Importa DLL" su una build custom.'
        'msg.dllImported'='Librerie FSR/DLSS (piu'' D3D12 e shader-replace) copiate accanto a larp.exe. Avvia la build: il frame gen sara'' disponibile.'
        'msg.dllImportFail'='Import DLL non riuscito. Serve una build LARP/LarpCity o una release con lo zip FULL.'
        'msg.dllAlready'='Le DLL FSR/DLSS sono gia'' presenti e corrette per questa build.'
        'msg.customUrlInvalid'='Link GitHub non valido. Usa https://github.com/utente/repo.'
        'msg.customCloning'='Clono la build da GitHub...'; 'msg.customCloneFail'='Clone fallito: '
        'msg.customNoBuild'='Nessun Cargo.toml o eseguibile trovato nel repository.'
        'msg.customAdded'='Build custom aggiunta.'; 'msg.customDeleted'='Build custom eliminata.'
        'msg.customDeleteConfirm'='Eliminare {0}? Il sorgente e la cache verranno rimossi; i salvataggi restano.'
        'msg.customNoGitZip'='Git non disponibile: scarico lo ZIP del repository da GitHub...'
        'msg.customZipFallback'='Clone git non riuscito: scarico lo ZIP da GitHub...'
        'msg.customZipUpdate'='Aggiornamento build custom via ZIP GitHub...'
        'saves.title'='Salvataggi'; 'saves.desc'='Importa da una cartella o ZIP (anche un backup) oppure esporta i salvataggi della build selezionata. Per un profilo completo servono sia "saves" sia "storage".'
        'saves.import'='Importa salvataggi'; 'saves.export'='Esporta salvataggi'; 'saves.folder'='Apri cartella'
        'msg.savesChoose'='Importare da un file ZIP (Si'') o da una cartella (No)?'
        'msg.savesPickZip'='Scegli il file ZIP dei salvataggi'
        'msg.savesPickFolder'='Scegli la cartella dei salvataggi'
        'msg.savesExportTitle'='Salva lo ZIP dei salvataggi'
        'msg.savesNotFound'='Nessuna cartella "saves" trovata nella selezione.'
        'msg.savesImported'='Salvataggi importati nella build selezionata.'
        'msg.savesImportFail'='Importazione salvataggi non riuscita: '
        'msg.savesExportDone'='Salvataggi esportati: '
        'msg.savesExportFail'='Esportazione non riuscita: '
        'msg.savesNone'='Nessun salvataggio trovato per questa build. Avvia il gioco almeno una volta o importa un backup.'
        'saves.lastSave'='Ultimo salvataggio'; 'saves.slots'='Slot'; 'saves.noSaves'='Nessun salvataggio trovato.'
        'saves.restore'='Ripristina backup'
        'saves.backupLabel'='Backup:'
        'msg.savesCloseGame'='Chiudi il gioco prima di importare i salvataggi.'
        'msg.savesNoProfile'='Profilo di salvataggio non trovato. Avvia il gioco almeno una volta, poi reimporta; oppure zippa la cartella del profilo che contiene "saves".'
        'msg.savesStorageMissing'='Manca la cartella "storage": il gioco puo'' vedere il profilo come vuoto e sovrascriverlo. Zippa la cartella profilo completa (che contiene "saves" e "storage") e reimporta.'
        'msg.savesSynced'='Salvataggi copiati da {1} in {0}.'
        'saves.summaryBuild'='Build'; 'saves.summaryProfile'='Profilo'; 'saves.summaryFiles'='File'; 'saves.summarySlot'='Slot'
        'saves.storageOk'='storage OK'; 'saves.storageMissing'='storage mancante'
        'dialog.allFiles'='Tutti i file'
        'dialog.executable'='Eseguibile'; 'dialog.zip'='ZIP'
        'msg.customToolchain'='Per compilare servono Rust e Visual Studio Build Tools (C++).'
        'msg.customToolchainInstall'='Prerequisiti mancanti. Installarli ora con winget? Puo'' richiedere admin, diversi GB e un riavvio.'
        'msg.customToolchainFail'='Installazione prerequisiti non completata.'
        'msg.customCompile'='Compilazione avviata in background.'
        'msg.customExePick'='Scegli l''eseguibile della build.'
        'msg.customNoCustom'='Nessuna build custom selezionata.'
        'updates.title'='Aggiornamenti'; 'updates.check'='Controlla aggiornamenti'; 'updates.checkDesc'='Verifica release e commit della build selezionata.'
        'updates.checkStable'='Controlla aggiornamenti stabili'; 'updates.checkStableDesc'='Cerca nuove release della build selezionata (stabili o pre-release/RC, in base al canale).'
        'updates.checkCommits'='Controlla nuovi commit'; 'updates.checkCommitsDesc'='Cerca commit piu recenti dell''ultima release installata. Non sono aggiornamenti ufficiali e possono rompere la build.'
        'updates.installCommits'='Installa nuovi commit'; 'updates.installCommitsDesc'='Compila e installa i commit trovati. Disponibile per tutte le build con sorgente (native e custom).'
        'msg.checkingCommits'='Controllo nuovi commit...'
        'msg.noCommitRepo'='Questa build non ha una repository per i commit.'
        'msg.checkCommitsFirst'='Prima controlla i nuovi commit.'
        'msg.gitMissing'='Git non disponibile: impossibile installare i commit.'
        'msg.rateLimit'='Limite API GitHub raggiunto. Riprova tra qualche minuto.'
        'msg.prepareSkipped'='Preparazione pipeline non disponibile per questa build.'
        'msg.prepareAfterCommit'='Preparazione pipeline avviata per {0}...'
        'log.gpuAuto'='GPU rilevata: {0}'
        'msg.noNewCommits'='Nessun nuovo commit per {0}.'
        'msg.newCommits'='{0}: {1} nuovi commit su {2} (head {3}).'
        'msg.commitsSourceOnly'='Questa build non ha un sorgente compilabile: i nuovi commit non sono installabili dal launcher. Serve una release.'
        'confirm.installCommits'='Questo tipo di aggiornamento potrebbe causare un malfunzionamento della build non essendo ancora stati rilasciati come release ufficiale. Vuoi procedere?'
        'log.commitsChecked'='Nuovi commit {0}: {1} (ramo {2}).'
        'log.commitsNone'='Nessun nuovo commit per {0}.'
        'log.commitsInstalled'='Commit {0} installato per {1}. Compilazione avviata.'
        'log.installingCommits'='Installo il commit {0} per {1}...'
        'log.commitBackup'='Backup commit: branch {0}, patch {1}'
        'log.commitBackupFail'='Backup commit: branch {0} non creata.'
        'log.commitBackupUntracked'='File non tracciati non inclusi nel backup: {0}'
        'log.commitsInstallFail'='Installazione commit non riuscita: {0}'
        'log.sourceCloning'='Clono il sorgente: {0}...'
        'log.sourceCloneFail'='Clone del sorgente non riuscito: {0}'
        'log.sourceDirBusy'='Cartella sorgente non vuota e non gestita da git: {0}'
        'log.sourceCommitMissing'='Commit {0} non presente nel sorgente.'
        'log.sourceCheckoutFail'='Checkout del commit {0} non riuscito.'
        'log.sourceCheckout'='Sorgente {0} impostato sul commit {1}.'
        'log.sourceBuildStart'='Compilazione da sorgente di {0} avviata...'
        'log.sourceBuildNoExe'='Compilazione completata ma eseguibile non trovato: {0}'
        'log.sourceBuildDone'='{0} ricompilata dal commit {1} (sha {2}) e installata.'
        'log.sourceInstallFail'='Copia della build compilata non riuscita: {0}'
        'msg.sourceBuildDone'='{0}: commit compilati e installati.'
        'status.commitsFound'='{0} nuovi commit ({1}, head {2})'
        'status.commitsNone'='Nessun nuovo commit.'
        'status.commitsError'='Controllo commit non riuscito: {0}'
        'status.commitsNotInstallable'='Build senza sorgente: i commit richiedono una release.'
        'updates.prepare'='Aggiorna & Prepara'; 'updates.prepareDesc'='Aggiorna il sorgente, ricompila se serve, traduce shader e scalda le pipeline. Il gioco deve essere chiuso.'
        'updates.backup'='Backup salvataggi'; 'updates.backupDesc'='Copia i salvataggi in backups\ con rotazione.'
        'pipes.title'='Pipelines e Shader'; 'pipes.translate'='Traduci shader'; 'pipes.translateDesc'='Traduce gli shader del gioco nella cache.'
        'pipes.warm'='Warm pipelines'; 'pipes.warmDesc'='Preriscalda le pipeline conosciute per ridurre i cali.'
        'pipes.rebuild'='Rigenera (traduci + warm)'; 'pipes.rebuildDesc'='Traduzione + warm completo.'
        'pipes.clear'='Pulisci shader / cache'; 'pipes.clearDesc'='Cancella shader, pipeline e immagini. Salvataggi e impostazioni restano.'
        'patch.title'='Patch'; 'patch.paging'='Patch paging'; 'patch.pagingDesc'='Rileva un pagefile insufficiente e lo porta al valore necessario (richiede admin e riavvio).'
        'patch.defender'='Esclusioni Defender'; 'patch.defenderDesc'='Aggiunge gioco, cache ed exe alle esclusioni.'
        'launcher.title'='Launcher'; 'launcher.update'='Controlla aggiornamenti launcher'; 'launcher.updateDesc'='Verifica il manifest di aggiornamento del launcher.'
        'launcher.updateNow'='Aggiorna ora'; 'launcher.downloading'='Scarico l''aggiornamento {0}...'
        'launcher.available'='Launcher {0} disponibile (attuale {1}).'
        'launcher.updateFail'='Aggiornamento non riuscito: '; 'launcher.ready'='Aggiornamento pronto: chiudo e applico...'
        'launchOptions.title'='Opzioni di avvio'; 'launchOptions.desc'='Queste impostazioni vengono applicate quando avvii la build selezionata. Le opzioni disponibili cambiano con la build.'
        'launchOptions.save'='Salva opzioni'; 'launchOptions.reset'='Ripristina'; 'launchOptions.extra'='Argomenti extra'
        'launchOptions.preset'='Preset:'; 'launchOptions.presetStable'='Stabile'; 'launchOptions.presetPerformance'='Prestazioni'; 'launchOptions.presetQuality'='Qualita'
        'launchOptions.presetApplied'='Preset {0} applicato.'; 'launchOptions.presetUnavailable'='Preset non disponibile per questa build.'
        'opt.group.video'='Video'; 'opt.group.performance'='Prestazioni'; 'opt.group.launch'='Avvio'
        'opt.windowMode'='Modalità finestra'; 'opt.resolution'='Risoluzione'; 'opt.frameRate'='Frame rate'
        'opt.upscaler'='Upscaler'; 'opt.upscalerMode'='Modalità upscaler'; 'opt.frameGeneration'='Frame generation'
        'opt.frameGenerator'='Frame generator'; 'opt.reflex'='NVIDIA Reflex'; 'opt.hdr'='HDR10'; 'opt.pipelineWorkers'='Pipeline workers'
        'launchOptions.none'='Nessuna opzione predefinita per questa build: usa gli argomenti extra.'
        'launchOptions.saved'='Opzioni di avvio salvate per {0}.'
        'optimize.title'='Ottimizzazione Build'; 'optimize.desc'='Ottimizzazioni CPU/GPU e mod native per la build selezionata. Le voci non presenti nel binario restano disattivate: non forziamo flag che la build non conosce.'
        'optimize.build'='Build: {0}'
        'optimize.support'='{0} opzioni supportate su {1} in questa build.'
        'optimize.missing'='Non presenti in questa build: {0}'
        'optimize.auto'='Auto'; 'optimize.on'='On'; 'optimize.off'='Off'
        'optimize.recommended'='Consigliato'; 'optimize.performance'='Prestazioni'; 'optimize.save'='Salva'; 'optimize.reset'='Ripristina'
        'optimize.saved'='Ottimizzazioni salvate per {0}. Riavvia il gioco.'
        'optimize.resetDone'='Ottimizzazioni ripristinate.'
        'optimize.presetDone'='Profilo {0} applicato.'
        'optimize.mods.title'='Mod native'; 'optimize.mods.desc'='La build carica i file .dll e .asi dalla cartella mods. Le mod eseguono codice sul PC: installa solo file fidati e chiudi il gioco prima di cambiarle.'
        'optimize.mods.open'='Apri cartella mods'; 'optimize.mods.refresh'='Aggiorna elenco'
        'optimize.mods.count'='{0} file .dll/.asi in {1} cartelle.'
        'optimize.mods.none'='Nessuna mod .dll/.asi trovata.'
        'optimize.mods.list'='File: {0}'
        'optimize.mods.warn'='Le mod eseguono codice: installa solo file fidati.'
        'optimize.group.lists'='Liste e submission (VODKA)'; 'optimize.group.cpu'='CPU e I/O'; 'optimize.group.compat'='Compatibilita e mod'
        'optimize.opt.defer'='Liste differite'; 'optimize.opt.deferDesc'='Scrive le chiamate delle liste e le traduce su thread separati (LARP_DEFER_LISTS).'
        'optimize.opt.thin_threads'='Thread traduzione liste'; 'optimize.opt.thin_threadsDesc'='Numero di thread che traducono le liste differite (LARP_THIN_THREADS).'
        'optimize.opt.thin_largest'='Liste piu grandi prima'; 'optimize.opt.thin_largestDesc'='Traduce prima le liste piu pesanti (LARP_THIN_LARGEST_FIRST).'
        'optimize.opt.submit_ahead'='Submit ahead'; 'optimize.opt.submit_aheadDesc'='Sposta le submission su un thread dedicato; richiede GPU timing (LARP_SUBMIT_AHEAD).'
        'optimize.opt.send_as_prepared'='Invio preparato'; 'optimize.opt.send_as_preparedDesc'='Divide i batch preparati in gruppi (LARP_SEND_AS_PREPARED).'
        'optimize.opt.coalesce_sends'='Unisci invii'; 'optimize.opt.coalesce_sendsDesc'='Unisce piu ExecuteCommandLists in un invio (LARP_COALESCE_SENDS).'
        'optimize.opt.upload_shared'='Arena upload condivisa'; 'optimize.opt.upload_sharedDesc'='Una sola arena di upload condivisa tra i thread (LARP_UPLOAD_ARENA_SHARED).'
        'optimize.opt.upload_ahead'='Refill upload in background'; 'optimize.opt.upload_aheadDesc'='Prepara la prossima arena di upload in background (LARP_UPLOAD_ARENA_AHEAD).'
        'optimize.opt.upload_retain'='Mantieni heap upload'; 'optimize.opt.upload_retainDesc'='Mantiene una riserva di heap upload tra i picchi (LARP_UPLOAD_HEAP_RETAIN).'
        'optimize.opt.heap_grow_one'='Crescita heap singola'; 'optimize.opt.heap_grow_oneDesc'='Una sola crescita heap per tipo alla volta (LARP_HEAP_GROW_ONE).'
        'optimize.opt.async_resident'='Residenza asincrona'; 'optimize.opt.async_residentDesc'='Rende residenti le texture nuove in modo asincrono (LARP_ASYNC_RESIDENT).'
        'optimize.opt.barrier_merge'='Unisci barrier'; 'optimize.opt.barrier_mergeDesc'='Unisce le barrier compatibili (LARP_BARRIER_MERGE).'
        'optimize.opt.cull_first'='Cull first'; 'optimize.opt.cull_firstDesc'='Scarta prima gli oggetti non visibili (LARP_CULL_FIRST).'
        'optimize.opt.bg_ecores'='Background su E-core'; 'optimize.opt.bg_ecoresDesc'='Sposta il lavoro di background sui core efficienti (LARP_BG_ECORES).'
        'optimize.opt.priority_boost'='Boost priorita'; 'optimize.opt.priority_boostDesc'='Alza la priorita dei thread del gioco (LARP_PRIORITY_BOOST).'
        'optimize.opt.cores'='Core CPU'; 'optimize.opt.coresDesc'='Affinita dei thread del gioco (LARP_CORES): fast, free, title o ccd.'
        'optimize.opt.subrender'='Worker subrender'; 'optimize.opt.subrenderDesc'='Thread di registrazione parallela (LARP_SUBRENDER_WORKERS); auto usa il massimo.'
        'optimize.opt.dstorage'='Worker DirectStorage'; 'optimize.opt.dstorageDesc'='Thread di decompressione DirectStorage (LARP_DSTORAGE_WORKERS); auto usa il limite RAM.'
        'optimize.opt.native_mods'='Mod native'; 'optimize.opt.native_modsDesc'='Auto lascia il default. On carica le mod (LARP_NO_MODS=0), Off le disattiva (LARP_NO_MODS=1).'
        'optimize.opt.weather_fix'='Fix meteo'; 'optimize.opt.weather_fixDesc'='Corregge il meteo/atmosfera (LARP_WEATHER_FIX).'
        'optimize.opt.first_person'='Prima persona'; 'optimize.opt.first_personDesc'='Vista in prima persona su on foot e veicoli (LARP_FIRST_PERSON).'
        'optimize.opt.one_queue'='Una coda (diagnostica)'; 'optimize.opt.one_queueDesc'='Esegue le submission compute sulla coda grafica (LARP_ONE_QUEUE). Solo diagnostica: puo ridurre gli FPS.'
        'optimize.opt.ultrawide'='Ultrawide'; 'optimize.opt.ultrawideDesc'='Abilita VI-Ultrawide se la build lo include (LARP_ULTRAWIDE).'
        'mods.title'='Mods'; 'mods.desc'='Mod curate e catalogo live PortWatch. Il launcher installa e aggiorna i file nella build; gli aggiornamenti vengono controllati all''avvio.'
        'mods.refresh'='Controlla aggiornamenti'; 'mods.openFolder'='Apri cartella mods'
        'mods.install'='Installa'; 'mods.update'='Aggiorna'; 'mods.installed'='Installata {0}'; 'mods.notInstalled'='Non installata'; 'mods.updateAvailable'='Aggiornamento {0} disponibile'; 'mods.upToDate'='Aggiornata'; 'mods.repo'='Repository'; 'mods.openTool'='Apri patch'
        'mods.checking'='Controllo aggiornamenti...'; 'mods.noRelease'='Nessuna release trovata'; 'mods.installDone'='{0} installata ({1}).'; 'mods.updateDone'='{0} aggiornata a {1}.'; 'mods.closeGame'='Chiudi il gioco prima di installare o aggiornare una mod.'; 'mods.error'='Mod non installata: {0}'; 'mods.updatesAvailable'='{0} mod da aggiornare.'; 'mods.open'='Apri Mods'
        'mods.cat.achievements'='Achievement'; 'mods.cat.camera'='Camera'; 'mods.cat.fix'='Fix / Tool'
        'mods.localAchievements'='Local Achievements'; 'mods.localAchievementsDesc'='Obiettivi locali con notifiche e lista F7. Nessun account o rete.'
        'mods.fpDrivecam'='fp-drivecam'; 'mods.fpDrivecamDesc'='Camera in prima persona dinamica per auto, moto, barche e aerei.'
        'mods.simPatch'='VODKA Simulation Patch'; 'mods.simPatchDesc'='Alza il limite del passo di simulazione quando gli FPS sono bassi. Non aumenta gli FPS.'
        'mods.requiresRuntime'='Seleziona una build LARP/VODKA con una cartella mods.'
        'mods.notSupported'='Questa build non carica mod dalla cartella mods. Seleziona LarpCity, LARP o VODKA.'
        'launcher.folder'='Apri cartella launcher'; 'launcher.folderDesc'='Apre la cartella con script e configurazione.'
        'launcher.logs'='Apri cartella log'; 'launcher.logsDesc'='Apre i log della build selezionata.'
        'launcher.diagnostics'='Esporta diagnostica'; 'launcher.diagnosticsDesc'='Crea uno ZIP con configurazione, log e build info.'
        'launcher.diagnosticsDone'='Diagnostica esportata: {0}'
        'launcher.manualUpdate'='Scarica ZIP aggiornamento'; 'launcher.manualUpdateDesc'='Salva l''ultimo ZIP nella cartella Download, senza chiudere il launcher.'
        'launcher.manualUpdateDone'='ZIP salvato: {0}'
        'launcher.logFilter'='Filtro log:'; 'log.all'='Tutto'; 'log.errors'='Solo errori'; 'log.warnings'='Errori e warning'
        'status.build'='Build'; 'status.game'='Gioco'; 'status.cache'='Cache'; 'status.backup'='Backup'
        'status.open'='APERTO'; 'status.closed'='chiuso'; 'status.runtimeMissing'='runtime LARP non installato'; 'status.runtimeReady'='runtime LARP pronto'
        'status.pagingSystem'='gestito dal sistema'
        'details.repo'='Repo'; 'details.exe'='Exe'; 'details.commit'='Commit'; 'details.buildInfo'='Info build'; 'details.runtime'='Runtime'
        'details.manifest'='Manifest'; 'details.config'='Config'; 'details.game'='Gioco'; 'details.bcpack'='BCPack'; 'details.build'='Build'
        'status.missing'='assente'; 'status.exeMissing'='exe assente'; 'status.precompiled'='build precompilata'; 'status.aligned'='allineata'; 'status.exeFromSource'='exe da {0}, sorgente a {1}'
        'msg.selected'='Build selezionata'; 'msg.checking'='Controllo aggiornamenti...'; 'msg.noUpdates'='Nessun aggiornamento disponibile.'
        'msg.updateAvailable'='Aggiornamento disponibile'; 'msg.buildOK'='Build allineata al sorgente.'; 'msg.buildNeed'='Ricompilazione necessaria'
        'msg.compiling'='Compilazione avviata...'; 'msg.compileDone'='Compilazione completata.'; 'msg.compileFail'='Compilazione fallita'
        'msg.gameOpen'='Il gioco e'' gia'' aperto.'; 'msg.gameClosed'='Il gioco non e'' aperto.'; 'msg.backupDone'='Backup salvato.'
        'msg.cacheCleared'='Cache pulite.'; 'msg.pagingOK'='Paging sufficiente.'; 'msg.pagingNeed'='Paging insufficiente: applico la patch.'
        'msg.pagingApplied'='Patch paging applicata. Riavvia il PC per attivarla.'
        'msg.launcherNoUrl'='URL aggiornamenti launcher non configurato.'; 'msg.launcherUpToDate'='Launcher aggiornato.'; 'msg.launcherAvailable'='Nuova versione del launcher disponibile.'
        'msg.larpMissing'='Runtime LARP non installato. Usa "Installa runtime LARP".'; 'msg.larpReady'='Runtime LARP pronto.'
        'msg.notForBuild'='Operazione non disponibile per questa build.'
        'settings.title'='Impostazioni launcher'; 'settings.subtitle'='Percorsi e aggiornamenti del launcher.'
        'settings.gameDirLabel'='Cartella del gioco'; 'settings.gameDirDesc'='La cartella che contiene game_scarlett_master.exe. Serve a entrambe le build.'
        'settings.browse'='Sfoglia...'; 'settings.save'='Salva'; 'settings.update'='Controlla aggiornamenti launcher'
        'settings.updateDesc'='Verifica il manifest di aggiornamento del launcher.'
        'settings.pick'='Scegli la cartella che contiene game_scarlett_master.exe.'
        'settings.bcpackLabel'='BCPack tables (Victory/Bogdy)'; 'settings.browseBcpack'='Sfoglia...'; 'settings.clearBcpack'='Rimuovi'
        'settings.bcpackPick'='Scegli il file BCPack tables'; 'settings.bcpackDesc'='File per Victory Bogdy 2.x e precedenti (passato come VICTORY_BCPACK_TABLES). Da Bogdy 3.x non serve: le tabelle BCPack sono integrate nel runtime.'
        'settings.telemetry'='Telemetria F8'
        'settings.telemetryDesc'='F8 mostra/nasconde la barra compatta; doppio F8 attiva la modalità estesa. La barra non intercetta i clic, non ruba il focus e si nasconde quando il gioco non è in primo piano.'
        'settings.telemetryPos'='Posizione:'; 'settings.telemetryScale'='Scala:'
        'settings.modMenu'='Mod menu (sperimentale)'
        'settings.modMenuDesc'='Installa VISE, il menu Spectre, Spectre Estates e il tachimetro su tutte le build del launcher. Default off. Solo single-player: non usarlo online.'
        'settings.modMenuOn'='Attivo su tutte le build. Riavvia il gioco: HOME menu Spectre, INSERT Spectre Estates; il tachimetro resta disponibile. Solo single-player.'
        'settings.modMenuOff'='Disattivato. Il tachimetro resta attivo su ogni build; il menu non si apre.'
        'settings.modMenuBusy'='Installazione/rimozione in corso...'
        'settings.modMenuGame'='Chiudi il gioco prima di attivare o disattivare il mod menu.'
        'settings.modMenuFail'='Mod menu non attivato: {0}'
        'settings.modMenuNoBuild'='Build non supportata: Kelvaroq richiede l''hook VISE dedicato.'
        'settings.modMenuMissing'='Script del menu mancante: verra'' ripristinato al prossimo avvio del gioco.'
        'settings.modMenuPending'='Si installa automaticamente al prossimo avvio della build selezionata.'
        'telemetry.topCenter'='Alto centro'; 'telemetry.topLeft'='Alto sinistra'; 'telemetry.topRight'='Alto destra'
        'telemetry.bottomCenter'='Basso centro'; 'telemetry.bottomLeft'='Basso sinistra'; 'telemetry.bottomRight'='Basso destra'
        'msg.bcpackMissing'='Questa versione di Victory Bogdy richiede il file BCPack. Impostalo in Impostazioni (Bogdy 3.x non ne ha bisogno).'
        'msg.clancyNeedsLauncher'='Clancy richiede DirectX 12 Agility SDK e FSR: il download automatico non e'' riuscito. Si apre Clancy Launcher: completa la configurazione una volta e premi PLAY.'
        'settings.saved'='Impostazioni salvate.'; 'settings.invalid'='Cartella non valida: game_scarlett_master.exe non trovato.'
        'msg.selectGame'='Seleziona la cartella del gioco per iniziare.'; 'msg.gameMissing'='Cartella del gioco non impostata. Vai in Impostazioni.'
        'confirm.installMissing'='L''eseguibile di {0} non è presente. Scaricarlo o compilarlo ora?'
        'msg.exeMissing'='Eseguibile di {0} non trovato. Usa Installa/Aggiorna build.'
        'msg.precompiled'='Build precompilata: usa l''installer o la release per aggiornarla.'
        'msg.precompiledUpdated'='Build precompilata: installata {0} - aggiornata (ultima release {1}).'
        'msg.precompiledNew'='Build precompilata: installata {0} - nuova release {1} disponibile.'
        'msg.larpClose'='LARP: chiudilo con Alt+F4 o dalla X. Il launcher non forza la chiusura, per non perdere la cache delle pipeline.'
        'msg.closeGameFirst'='Chiudi prima il gioco.'
        'msg.closeForRuntime'='Chiudi {0} prima di aggiornare il runtime.'
        'msg.closeForUpdate'='Chiudi {0} prima di aggiornare.'
        'msg.convertNoAssets'='Questa build non pubblica varianti AMD e NVIDIA separate.'
        'msg.gpuOnly'='Questa build supporta solo {0}: non esiste una variante {1}.'
        'msg.gpuMismatch'='Questa build richiede hardware {0}, ma la GPU rilevata e'' {1}. Continuare comunque? Per AMD usa VODKA RDNA.'
        'msg.runtimeInitFailMissing'='Inizializzazione runtime di {0} non riuscita. File mancanti: {1}. Dettagli in {2}.'
        'msg.runtimeInitFailLog'='Inizializzazione runtime di {0} non riuscita (exit {1}). Dettagli in {2}.'
        'msg.vodkaShadersMissing'='VODKA non puo'' avviarsi: manca la cartella shader-replace. Usa Installa nella pagina Build per riparare.'
        'msg.vodkaLaunchFail'='VODKA non si e'' avviato (exit {0}). Controlla {1}.'
        'log.vodkaShadersMissing'='VODKA: cartella shader-replace mancante, avvio bloccato.'
        'log.vodkaLaunchFail'='VODKA non si avvia (exit {0}). Dettagli in {1}.'
        'confirm.installGpuVariant'='La variante {1} di {0} non è installata. Scaricarla ora? Salvataggi, cache e impostazioni restano.'
        'confirm.convertGpu'='Convertire {0} a {1} (attuale {2})? Verranno mantenuti salvataggi, cache e impostazioni.'
        'log.convertGpu'='Conversione GPU di {0} verso {1}...'
        'log.savesSync'='Salvataggi sincronizzati: {0} file ({1})'
        'log.savesAligned'='Salvataggi gia'' allineati per {0}.'
        'log.launchOptionsReset'='Opzioni avvio ripristinate: {0}'
        'log.customCloning'='Clono la build custom: {0}...'
        'log.customCloneFail'='Clone build custom non riuscito: {0}'
        'log.customAdded'='Build custom aggiunta: {0}'
        'log.customProfile'='Build custom: motore {1} rilevato per {0}.'
        'log.docMissing'='Prerequisiti mancanti per {0}: {1}'
        'log.kestrelRuntime'='Kestrel: manca {0}. Copia la cartella runtime o installa una build Victory/LARP.'
        'log.customDeleted'='Build custom eliminata: {0}'
        'log.bcpackPath'='BCPack: {0}'
        'log.savesImportFail'='Import salvataggi non riuscito: {0}'
        'log.savesExportDone'='Salvataggi esportati: {0}'
        'log.savesExportFail'='Export salvataggi non riuscito: {0}'
        'log.versionFail'='Versioni non disponibili: {0}'
        'log.buildNeed'='Build da aggiornare: {0}'
        'log.cacheCleared'='Cache pulite: {0} MB'
        'log.releaseInstallFail'='Installazione release non riuscita: {0}'
        'log.launcherUpdateFail'='Aggiornamento launcher non riuscito: {0}'
        'log.launcherAvailable'='Launcher {0} disponibile.'
        'log.compileFail'='Compilazione fallita ({0}).'
        'log.crashLine'='[CRASH] {0}'
        'log.selected'='Build selezionata: {0}'
        'log.setup'='Setup: {0} - GPU {1} - BCPack {2}'
        'log.savesImported'='Salvataggi importati in {0} (profilo {1}, {2} file, {3}, slot: {4}) -> {5}'
        'log.customExeSet'='Build custom: exe impostato a {0}'
        'log.sourceReady'='Sorgente pronto: {0}'
        'log.savesSyncFail'='Sync salvataggi: {0}'
        'log.ensureFail'='Download ENSURE fallito: {0}'
        'log.uacFail'='UAC: {0}'
        'log.larpLibsFail'='Librerie LARP: {0}'
        'log.zipFail'='ZIP: {0}'
        'saves.scopeAll'='tutte le build'
        'msg.toolchainMissing'='ENSURE-TOOLCHAIN.ps1 assente.'
        'msg.runtimeUpdated'='{0} aggiornato a {1}. Salvataggi, cache e impostazioni sono stati preservati.'
        'msg.bogdyUpdated'='{0} aggiornato a {1}. Il primo avvio puo'' richiedere alcuni minuti per la preparazione shader.'
        'msg.viseUpdated'='VISE aggiornato per {0}: {1} -> {2}.'
        'msg.viseAutoUpdated'='VISE aggiornato alla versione {0} ({1}).'
        'msg.updateFail'='Aggiornamento {0} non riuscito: '
        'confirm.toolchain'='Prerequisiti mancanti. Installarli ora con winget? Puo'' richiedere admin, diversi GB e un riavvio. Mancante: {0}'
        'confirm.clearCaches'='Cancellare shader, pipeline e immagini di {0}? Salvataggi e impostazioni restano.'
        'confirm.prepare'='Aggiorna, ricompila se serve, traduci e scalda {0}? Puo'' richiedere 15-40 minuti.'
        'confirm.openRelease'='Ultima release {0} per {1}. Aprire la pagina?'
        'confirm.larpUpdate'='Aggiornamento LARP disponibile: {0} (installato {1}). Aggiornare ora? Salvataggi, cache e impostazioni restano.'
        'log.crash'='CRASH'; 'log.crashMonitor'='Monitor crash attivo: {0} file di log controllati.'
        'log.crashDump'='Nuovo crash dump rilevato: {0}'
        'log.channel'='Canale aggiornamenti {0}: {1}'
        'log.gpuSelected'='GPU {0}: {1}'
        'log.gpuVariantMissing'='Variante {1} di {0} non installata: usa "Aggiorna build" per scaricarla.'
        'log.version'='Versione {0}: {1}'
        'log.ready'='Launcher pronto.'
        'log.build'='Build: {0}'
        'log.toolchainDownloaded'='ENSURE-TOOLCHAIN.ps1 scaricato.'
        'log.prereqInstall'='Installazione prerequisiti (UAC)...'
        'log.downloadLibs'='Scarico le librerie FSR/DLSS per {0}...'
        'log.libsReady'='Librerie LARP pronte: {0} ({1})'
        'log.libsNoFsr'='Librerie LARP: cartella bin/fsr non trovata nello zip.'
        'log.libsCopied'='Copiate {0} cartelle runtime (fsr/dlss/D3D12/shader-replace) in {1}'
        'log.importDlls'='Importo le DLL FSR/DLSS in {0}...'
        'log.zipExtract'='Estraggo la build ZIP: {0}'
        'log.latestRelease'='Ultima release{0}: {1}'
        'log.upstreamRelease'='Upstream: release {0} disponibile.'
        'log.upstreamAtTag'="Upstream: gia' al tag {0}."
        'log.upstreamTagMissing'='Upstream: tag {0} non trovato in locale.'
        'log.upstreamCommits'='Upstream: {0} commit nuovi su origin/main.'
        'log.upstreamNoCommits'='Upstream: nessun commit nuovo.'
        'log.upstreamFetchFail'='Upstream: fetch non riuscito.'
        'log.upstreamNoGit'='Upstream: git non disponibile.'
        'log.savesMigrated'='Salvataggi esistenti migrati da {0} a {1}'
        'log.scriptMissing'='Script assente: {0}'
        'log.seriesXMissing'="series-x.cmd assente: uso la modalita' Series S."
        'log.fsrForced'='LARP: FSR 3.1 forzato (LARP_FSR_VERSION=3).'
        'log.rebuildStarted'='Rigenerazione avviata (translate + warm, {0}).'
        'log.compileRunning'='Compilazione gia in corso.'
        'log.manifestMissing'='Cargo.toml assente: build non compilabile automaticamente.'
        'log.customCheckout'='Build custom: checkout tag {0}.'
        'log.customZipTag'='Build custom: sorgente del tag {0} scaricato (ZIP).'
        'log.updatingFromChannel'='Aggiorno {0} dal canale {1}...'
        'log.customUpdatedTag'='Build custom aggiornata a {0} ({1}).'
        'log.customInstallFail'='Installazione build custom non riuscita: {0}'
        'log.installingRelease'='Installo la release/tag {0} per {1}...'
        'log.releaseInstalled'='Release {0} installata (build precompilata).'
        'log.releaseSetCompile'='Release {0} impostata; compilazione avviata.'
        'log.customTagUpdated'='Build custom aggiornata al tag {0}.'
        'log.checkoutFailedBranch'='Checkout tag {0} non riuscito: uso il branch.'
        'log.customBranchUpdated'='Build custom: sorgente aggiornato (branch).'
        'log.customZipUpdated'='Build custom: sorgente aggiornato (ZIP{0}).'
        'log.larpSourceUpdate'='LARP: aggiorno il sorgente e ricompilo.'
        'log.larpNoGit'='LARP: git non disponibile, uso il sorgente presente.'
        'log.defenderRequest'='Richiesta esclusioni Defender (UAC)...'
        'log.downloadRuntime'='Download runtime {0}...'
        'log.pagefileScriptMissing'='PATCH-PAGEFILE.ps1 assente.'
        'log.pagingAdmin'='Patch paging: richiesta admin...'
        'log.downloading'='Download {0}...'
        'log.updated'='{0} aggiornato: {1}'
        'log.noRelease'='Nessuna release trovata.'
        'log.launching'='Avvio {0} ({1})...'
        'log.savesMissing'='Salvataggi assenti: {0}'
        'log.minixsD3D12'='MiniXS: installo il runtime D3D12...'
        'log.minixsDlss'='MiniXS: scarico DLSS/Streamline...'
        'log.minixsFsr'='MiniXS: scarico FidelityFX FSR...'
        'log.vodkaRuntimes'='VODKA: scarico i runtime D3D12/DLSS/FSR...'
        'log.runtimeRepair'='Riparo i runtime di {0}...'
        'log.vodkaRuntimesFail'='Runtime VODKA non installati (exit {0}).'
        'log.minixsRuntimes'='MiniXS: verifico e installo i runtime...'
        'log.minixsRuntimesFail'='Runtime MiniXS non installati.'
        'msg.runtimeInitFail'='Inizializzazione runtime di {0} non riuscita. Controlla la connessione e riprova.'
        'log.runtimeUpdatedFull'='Runtime {0} aggiornato: {1} ({2})'
        'log.backupConfig'='Backup configurazioni precedenti: {0}'
        'log.prepareStarted'='Aggiorna & Prepara: avviato.'
        'log.noBuildLarp'='Build LARP non configurata.'
        'log.buildCustomReady'='Build custom pronta ({0}).'
        'msg.versionFail'='Versioni non disponibili: '
        'log.releaseCheck'='Controllo release: {0}'
        'log.exeMissing'='Exe assente: {0}'
        'log.customUpdate'='Aggiornamento custom: {0}'
        'log.defenderOff'='Esclusioni annullate/errore: {0}'
        'log.preparePipeline'='Preparazione pipeline: {0}'
        'log.prepareEnded'='Aggiorna & Prepara: processo terminato ({0}).'
        'log.windowDrag'='Trascinamento finestra: {0}'
        'log.launchGame'='Avvio {0}: {1}'
        'log.backupStart'='Backup salvataggi...'
        'log.statusTimer'='Timer stato: {0}'
        'log.internalError'='Errore interno gestito: {0}'
        'log.autoBuildTimer'='Timer autoBuild: {0}'
        'download.start'='Scarico {0}...'; 'download.done'='Download completato: {0}'
        'download.cancel'='Annulla'; 'download.cancelled'='Download annullato.'
        'download.shaFail'='Il file scaricato non corrisponde allo SHA256 della release.'
    }
    en = @{
        'app.title'='Spectre Launcher VI'
        'common.yes'='Yes'; 'common.no'='No'; 'common.cancel'='Cancel'; 'common.ok'='OK'
        'header.drag'='Drag to move'
        'nav.home'='Home'; 'nav.build'='Build'; 'nav.custom'='Custom builds'; 'nav.launch'='Launch options'; 'nav.optimize'='Build Optimization'; 'nav.mods'='Mods'; 'nav.saves'='Saves'; 'nav.updates'='Updates'; 'nav.pipes'='Pipelines & Shaders'; 'nav.patch'='Patch'; 'nav.launcher'='Launcher'
        'home.title'='Launch'; 'home.subtitle'='The selected build is ready. Save backup and update check included.'
        'home.play'='LAUNCH GAME'; 'home.playDesc'='Starts the selected build. If the game is open, close it first.'
        'home.quickSetup'='Recommended setup'; 'home.quickSetupDesc'='Detects GPU and BCPack, selects LarpCity AMD/NVIDIA and prepares the build.'
        'msg.quickSetupDone'='Setup: {0}. BCPack: {1}.'; 'msg.quickSetupBcpackFound'='found'; 'msg.quickSetupBcpackNotSet'='not set'
        'msg.quickSetupInstall'='Install/update {0} now?'; 'msg.gpuUnknown'='Unknown GPU'
        'build.updateAvailable'='{0}: new release {1} available.'
        'confirm.restoreBackup'='Restore the most recent backup of {0}? Current saves will be copied to backups first.'
        'msg.restoreDone'='Backup restored for {0}.'; 'msg.noBackup'='No backup found for {0}.'
        'home.close'='CLOSE GAME'; 'home.closeDesc'='Closes the game safely (saves pipelines).'
        'home.buildLabel'='Build'; 'home.gameLabel'='Game'; 'home.cacheLabel'='Cache'; 'home.backupLabel'='Backup'
        'build.title'='Select build'; 'build.subtitle'='Choose which compatibility layer to use. The update check follows the selected build.'

        'build.minixsDesc'='Minimal AMD/NVIDIA runtime for low VRAM and RAM. Releases from Androtim/MiniXS.'
        'build.vodkaDesc'='VODKA runtime (NVIDIA only), performance oriented. Releases from git.vodka.build/skuza/vodka.'
        'build.vodkardnaDesc'='VODKA with experimental AMD RDNA 2/3/4 support and VODKA optimizations. Releases from git.vodka.build/skuza/vodka.'
        'build.vodkacontinuedDesc'='Vodka Continued: maintained VODKA fork with lower memory use and fewer freezes, a new launcher, FSR/DLSS/XeSS and frame generation. Downloads and updates from Codefloe with a GTA Hub mirror.'
        'build.larp'='LARP (AMD)'; 'build.larpDesc'='Community AMD fork. Updates from iceboerg00/larp-amd. Requires the LARP runtime.'
        'build.larpcity'='LarpCity'; 'build.larpcityDesc'='LarpCity for Windows: stable or pre-release/RC, with an AMD/NVIDIA selector.'
        'build.bogdy'='Victory Bogdy'; 'build.bogdyDesc'='BY BOGDY AMD: stable or pre-release from git.victorybogdy.com/victory-bogdy/victory-bogdy.'
        'build.update'='Update build'; 'build.manageCustom'='Custom builds'
        'build.customUrl'='GitHub URL or local ZIP'
        'build.check'='Check build updates'; 'build.compile'='Compile'; 'build.folder'='Open folder'
        'build.install'='Install LARP runtime'; 'build.installDesc'='Downloads and installs the selected release (stable or pre-release), keeping saves, cache and settings.'
        'build.customTitle'='Build custom'; 'build.customDesc'='Add a GitHub fork: the launcher clones it, detects it, compiles it and prepares cache/data. The build stays in the list until you delete it.'
        'build.customAdd'='Add build'; 'build.customExe'='Set exe'; 'build.customDelete'='Delete'; 'build.customEmpty'='No custom builds.'
        'build.customCount'='{0} custom build(s).'
        'build.customAddZip'='Add from ZIP'
        'msg.customZipPick'='Choose the build ZIP file'
        'msg.customZipInvalid'='The ZIP contains neither a Cargo.toml nor an executable.'
        'build.importDlls'='Import FSR/DLSS DLLs'
        'build.channel'='Channel:'; 'build.channelStable'='Stable'; 'build.channelPre'='Pre-release / RC'
        'build.version'='Version:'; 'build.versionAuto'='Auto (latest)'
        'build.convertGpu'='Switch GPU variant'; 'build.convertGpuDesc'='Downloads the AMD/NVIDIA variant of the same release and replaces only the runtime, keeping saves, cache and settings. Works only when the release publishes both variants.'
        'build.console'='Launch:'; 'build.consoleS'='Series S'; 'build.consoleX'='Series X'
        'build.gpu'='GPU:'
        'build.gpuSwitchDesc'='Switch AMD/NVIDIA variant. If the variant is not installed, the launcher offers to download it (saves and cache stay).'
        'build.releaseLink'='Release/tag link (optional):'
        'build.installRelease'='Install release from link'
        'msg.releaseOnlyCustom'='Select a custom build.'
        'msg.releaseUrlInvalid'='Invalid release/tag link. Example: https://github.com/larpcity/larp/releases/tag/v1.2.6-rc.1 or just the tag.'
        'msg.releaseRepoMismatch'='The link is for {0}, but the build uses {1}. Continue anyway?'
        'msg.releaseInstallFail'='Release install failed: '
        'msg.dllNotLarp'='This build is not LARP: FSR/DLSS DLLs apply to LARP/LarpCity builds.'
        'msg.dllManaged'='The managed LARP build already has the DLLs. Use "Import DLLs" on a custom build.'
        'msg.dllImported'='FSR/DLSS libraries (plus D3D12 and shader-replace) copied next to larp.exe. Launch the build: frame generation will be available.'
        'msg.dllImportFail'='DLL import failed. A LARP/LarpCity build or a release with the FULL zip is required.'
        'msg.dllAlready'='FSR/DLSS DLLs are already present and correct for this build.'
        'msg.customUrlInvalid'='Invalid GitHub link. Use https://github.com/user/repo.'
        'msg.customCloning'='Cloning the build from GitHub...'; 'msg.customCloneFail'='Clone failed: '
        'msg.customNoBuild'='No Cargo.toml or executable found in the repository.'
        'msg.customAdded'='Custom build added.'; 'msg.customDeleted'='Custom build deleted.'
        'msg.customDeleteConfirm'='Delete {0}? Source and cache will be removed; saves are kept.'
        'msg.customNoGitZip'='Git not available: downloading the repository ZIP from GitHub...'
        'msg.customZipFallback'='Git clone failed: downloading the ZIP from GitHub...'
        'msg.customZipUpdate'='Updating custom build via GitHub ZIP...'
        'saves.title'='Saves'; 'saves.desc'='Import from a folder or ZIP (even a backup) or export the selected build saves. A full profile needs both "saves" and "storage".'
        'saves.import'='Import saves'; 'saves.export'='Export saves'; 'saves.folder'='Open folder'
        'msg.savesChoose'='Import from a ZIP file (Yes) or from a folder (No)?'
        'msg.savesPickZip'='Choose the saves ZIP file'
        'msg.savesPickFolder'='Choose the saves folder'
        'msg.savesExportTitle'='Save the saves ZIP'
        'msg.savesNotFound'='No "saves" folder found in the selection.'
        'msg.savesImported'='Saves imported into the selected build.'
        'msg.savesImportFail'='Saves import failed: '
        'msg.savesExportDone'='Saves exported: '
        'msg.savesExportFail'='Export failed: '
        'msg.savesNone'='No saves found for this build. Start the game once or import a backup.'
        'saves.lastSave'='Last save'; 'saves.slots'='Slots'; 'saves.noSaves'='No saves found.'
        'saves.restore'='Restore backup'
        'saves.backupLabel'='Backup:'
        'msg.savesCloseGame'='Close the game before importing saves.'
        'msg.savesNoProfile'='Save profile not found. Start the game once, then import again; or zip the profile folder that contains "saves".'
        'msg.savesStorageMissing'='The "storage" folder is missing: the game may see the profile as empty and overwrite it. Zip the full profile folder (containing both "saves" and "storage") and import again.'
        'msg.savesSynced'='Saves copied from {1} to {0}.'
        'saves.summaryBuild'='Build'; 'saves.summaryProfile'='Profile'; 'saves.summaryFiles'='Files'; 'saves.summarySlot'='Slot'
        'saves.storageOk'='storage OK'; 'saves.storageMissing'='storage missing'
        'dialog.allFiles'='All files'
        'dialog.executable'='Executable'; 'dialog.zip'='ZIP'
        'msg.customToolchain'='Rust and Visual Studio Build Tools (C++) are required to compile.'
        'msg.customToolchainInstall'='Missing prerequisites. Install them now with winget? This may require admin, several GB and a restart.'
        'msg.customToolchainFail'='Prerequisite installation did not complete.'
        'msg.customCompile'='Compilation started in the background.'
        'msg.customExePick'='Choose the build executable.'
        'msg.customNoCustom'='No custom build selected.'
        'updates.title'='Updates'; 'updates.check'='Check for updates'; 'updates.checkDesc'='Checks releases and commits for the selected build.'
        'updates.checkStable'='Check stable updates'; 'updates.checkStableDesc'='Checks for new releases of the selected build (stable or pre-release/RC, depending on the channel).'
        'updates.checkCommits'='Check new commits'; 'updates.checkCommitsDesc'='Checks for commits newer than the last installed release. They are not official updates and may break the build.'
        'updates.installCommits'='Install new commits'; 'updates.installCommitsDesc'='Builds and installs the commits found. Available for all builds with source (native and custom).'
        'msg.checkingCommits'='Checking new commits...'
        'msg.noCommitRepo'='This build has no repository for commits.'
        'msg.checkCommitsFirst'='Check new commits first.'
        'msg.gitMissing'='Git not available: cannot install commits.'
        'msg.rateLimit'='GitHub API rate limit reached. Try again in a few minutes.'
        'msg.prepareSkipped'='Pipeline preparation is not available for this build.'
        'msg.prepareAfterCommit'='Pipeline preparation started for {0}...'
        'log.gpuAuto'='Detected GPU: {0}'
        'msg.noNewCommits'='No new commits for {0}.'
        'msg.newCommits'='{0}: {1} new commits on {2} (head {3}).'
        'msg.commitsSourceOnly'='This build has no compilable source: new commits cannot be installed by the launcher. A release is required.'
        'confirm.installCommits'='This kind of update may break the build because it has not been released officially yet. Do you want to proceed?'
        'log.commitsChecked'='New commits {0}: {1} (branch {2}).'
        'log.commitsNone'='No new commits for {0}.'
        'log.commitsInstalled'='Commit {0} installed for {1}. Compilation started.'
        'log.installingCommits'='Installing commit {0} for {1}...'
        'log.commitBackup'='Commit backup: branch {0}, patch {1}'
        'log.commitBackupFail'='Commit backup: branch {0} not created.'
        'log.commitBackupUntracked'='Untracked files not included in the backup: {0}'
        'log.commitsInstallFail'='Commit installation failed: {0}'
        'log.sourceCloning'='Cloning source: {0}...'
        'log.sourceCloneFail'='Source clone failed: {0}'
        'log.sourceDirBusy'='Source folder is not empty and not managed by git: {0}'
        'log.sourceCommitMissing'='Commit {0} not found in the source.'
        'log.sourceCheckoutFail'='Checkout of commit {0} failed.'
        'log.sourceCheckout'='Source {0} set to commit {1}.'
        'log.sourceBuildStart'='Source build of {0} started...'
        'log.sourceBuildNoExe'='Build finished but executable not found: {0}'
        'log.sourceBuildDone'='{0} rebuilt from commit {1} (sha {2}) and installed.'
        'log.sourceInstallFail'='Copy of the compiled build failed: {0}'
        'msg.sourceBuildDone'='{0}: commits compiled and installed.'
        'status.commitsFound'='{0} new commits ({1}, head {2})'
        'status.commitsNone'='No new commits.'
        'status.commitsError'='Commit check failed: {0}'
        'status.commitsNotInstallable'='Build without source: commits require a release.'
        'updates.prepare'='Update & Prepare'; 'updates.prepareDesc'='Updates the source, rebuilds if needed, translates shaders and warms pipelines. The game must be closed.'
        'updates.backup'='Backup saves'; 'updates.backupDesc'='Copies saves to backups\ with rotation.'
        'pipes.title'='Pipelines & Shaders'; 'pipes.translate'='Translate shaders'; 'pipes.translateDesc'='Translates the game shaders into the cache.'
        'pipes.warm'='Warm pipelines'; 'pipes.warmDesc'='Pre-warms known pipelines to reduce hitches.'
        'pipes.rebuild'='Rebuild (translate + warm)'; 'pipes.rebuildDesc'='Full translation + warm-up.'
        'pipes.clear'='Clear shaders / cache'; 'pipes.clearDesc'='Deletes shaders, pipelines and images. Saves and settings stay.'
        'patch.title'='Patch'; 'patch.paging'='Paging patch'; 'patch.pagingDesc'='Detects an insufficient pagefile and raises it to the needed size (admin + restart).'
        'patch.defender'='Defender exclusions'; 'patch.defenderDesc'='Adds game, cache and exe to the exclusions.'
        'launcher.title'='Launcher'; 'launcher.update'='Check launcher updates'; 'launcher.updateDesc'='Checks the launcher update manifest.'
        'launcher.updateNow'='Update now'; 'launcher.downloading'='Downloading update {0}...'
        'launcher.available'='Launcher {0} available (current {1}).'
        'launcher.updateFail'='Update failed: '; 'launcher.ready'='Update ready: closing and applying...'
        'launchOptions.title'='Launch options'; 'launchOptions.desc'='These settings are applied when you start the selected build. The available options change with the build.'
        'launchOptions.save'='Save options'; 'launchOptions.reset'='Reset'; 'launchOptions.extra'='Extra arguments'
        'launchOptions.preset'='Preset:'; 'launchOptions.presetStable'='Stable'; 'launchOptions.presetPerformance'='Performance'; 'launchOptions.presetQuality'='Quality'
        'launchOptions.presetApplied'='Preset {0} applied.'; 'launchOptions.presetUnavailable'='Preset not available for this build.'
        'opt.group.video'='Video'; 'opt.group.performance'='Performance'; 'opt.group.launch'='Launch'
        'opt.windowMode'='Window mode'; 'opt.resolution'='Resolution'; 'opt.frameRate'='Frame rate'
        'opt.upscaler'='Upscaler'; 'opt.upscalerMode'='Upscaler mode'; 'opt.frameGeneration'='Frame generation'
        'opt.frameGenerator'='Frame generator'; 'opt.reflex'='NVIDIA Reflex'; 'opt.hdr'='HDR10'; 'opt.pipelineWorkers'='Pipeline workers'
        'launchOptions.none'='No built-in options for this build: use the extra arguments.'
        'launchOptions.saved'='Launch options saved for {0}.'
        'optimize.title'='Build Optimization'; 'optimize.desc'='CPU/GPU optimizations and native mods for the selected build. Options missing from the binary stay disabled: we never force flags the build does not know.'
        'optimize.build'='Build: {0}'
        'optimize.support'='{0} of {1} options supported by this build.'
        'optimize.missing'='Not present in this build: {0}'
        'optimize.auto'='Auto'; 'optimize.on'='On'; 'optimize.off'='Off'
        'optimize.recommended'='Recommended'; 'optimize.performance'='Performance'; 'optimize.save'='Save'; 'optimize.reset'='Reset'
        'optimize.saved'='Build optimizations saved for {0}. Restart the game.'
        'optimize.resetDone'='Build optimizations reset.'
        'optimize.presetDone'='Profile {0} applied.'
        'optimize.mods.title'='Native mods'; 'optimize.mods.desc'='The build loads .dll and .asi files from the mods folder. Mods run code on your PC: only install trusted files and close the game before changing them.'
        'optimize.mods.open'='Open mods folder'; 'optimize.mods.refresh'='Refresh list'
        'optimize.mods.count'='{0} .dll/.asi files in {1} folders.'
        'optimize.mods.none'='No .dll/.asi mods found.'
        'optimize.mods.list'='Files: {0}'
        'optimize.mods.warn'='Mods run code: only install trusted files.'
        'optimize.group.lists'='Lists & submission (VODKA)'; 'optimize.group.cpu'='CPU & I/O'; 'optimize.group.compat'='Compatibility & mods'
        'optimize.opt.defer'='Deferred lists'; 'optimize.opt.deferDesc'='Writes list calls down and translates them on separate threads (LARP_DEFER_LISTS).'
        'optimize.opt.thin_threads'='List translation threads'; 'optimize.opt.thin_threadsDesc'='Threads translating deferred lists (LARP_THIN_THREADS).'
        'optimize.opt.thin_largest'='Largest lists first'; 'optimize.opt.thin_largestDesc'='Translates the heaviest lists first (LARP_THIN_LARGEST_FIRST).'
        'optimize.opt.submit_ahead'='Submit ahead'; 'optimize.opt.submit_aheadDesc'='Moves submissions to a dedicated thread; requires GPU timing (LARP_SUBMIT_AHEAD).'
        'optimize.opt.send_as_prepared'='Send as prepared'; 'optimize.opt.send_as_preparedDesc'='Splits prepared batches into groups (LARP_SEND_AS_PREPARED).'
        'optimize.opt.coalesce_sends'='Coalesce sends'; 'optimize.opt.coalesce_sendsDesc'='Batches multiple ExecuteCommandLists into one submission (LARP_COALESCE_SENDS).'
        'optimize.opt.upload_shared'='Shared upload arenas'; 'optimize.opt.upload_sharedDesc'='One upload arena shared by the threads (LARP_UPLOAD_ARENA_SHARED).'
        'optimize.opt.upload_ahead'='Background upload refill'; 'optimize.opt.upload_aheadDesc'='Prepares the next upload arena in the background (LARP_UPLOAD_ARENA_AHEAD).'
        'optimize.opt.upload_retain'='Retain upload heap'; 'optimize.opt.upload_retainDesc'='Keeps a bounded upload heap reserve across bursts (LARP_UPLOAD_HEAP_RETAIN).'
        'optimize.opt.heap_grow_one'='One heap grow at a time'; 'optimize.opt.heap_grow_oneDesc'='Only one heap creation per kind at a time (LARP_HEAP_GROW_ONE).'
        'optimize.opt.async_resident'='Async residency'; 'optimize.opt.async_residentDesc'='Makes new read-only textures resident asynchronously (LARP_ASYNC_RESIDENT).'
        'optimize.opt.barrier_merge'='Merge barriers'; 'optimize.opt.barrier_mergeDesc'='Merges compatible barriers (LARP_BARRIER_MERGE).'
        'optimize.opt.cull_first'='Cull first'; 'optimize.opt.cull_firstDesc'='Culls invisible objects earlier (LARP_CULL_FIRST).'
        'optimize.opt.bg_ecores'='Background on E-cores'; 'optimize.opt.bg_ecoresDesc'='Moves background work to efficiency cores (LARP_BG_ECORES).'
        'optimize.opt.priority_boost'='Priority boost'; 'optimize.opt.priority_boostDesc'='Raises the game threads priority (LARP_PRIORITY_BOOST).'
        'optimize.opt.cores'='CPU cores'; 'optimize.opt.coresDesc'='Game thread affinity (LARP_CORES): fast, free, title or ccd.'
        'optimize.opt.subrender'='Subrender workers'; 'optimize.opt.subrenderDesc'='Parallel recording threads (LARP_SUBRENDER_WORKERS); auto uses the maximum.'
        'optimize.opt.dstorage'='DirectStorage workers'; 'optimize.opt.dstorageDesc'='DirectStorage decompression threads (LARP_DSTORAGE_WORKERS); auto uses the RAM cap.'
        'optimize.opt.native_mods'='Native mods'; 'optimize.opt.native_modsDesc'='Auto keeps the default. On loads mods (LARP_NO_MODS=0), Off disables them (LARP_NO_MODS=1).'
        'optimize.opt.weather_fix'='Weather fix'; 'optimize.opt.weather_fixDesc'='Fixes weather/atmosphere rendering (LARP_WEATHER_FIX).'
        'optimize.opt.first_person'='First person'; 'optimize.opt.first_personDesc'='First-person view on foot and in vehicles (LARP_FIRST_PERSON).'
        'optimize.opt.one_queue'='One queue (diagnostic)'; 'optimize.opt.one_queueDesc'='Runs compute submissions on the graphics queue (LARP_ONE_QUEUE). Diagnostic only: may lower FPS.'
        'optimize.opt.ultrawide'='Ultrawide'; 'optimize.opt.ultrawideDesc'='Enables VI-Ultrawide when the build includes it (LARP_ULTRAWIDE).'
        'mods.title'='Mods'; 'mods.desc'='Curated mods and live PortWatch catalogue. The launcher installs and updates files in the build; updates are checked at startup.'
        'mods.refresh'='Check updates'; 'mods.openFolder'='Open mods folder'
        'mods.install'='Install'; 'mods.update'='Update'; 'mods.installed'='Installed {0}'; 'mods.notInstalled'='Not installed'; 'mods.updateAvailable'='Update {0} available'; 'mods.upToDate'='Up to date'; 'mods.repo'='Repository'; 'mods.openTool'='Open patch'
        'mods.checking'='Checking updates...'; 'mods.noRelease'='No release found'; 'mods.installDone'='{0} installed ({1}).'; 'mods.updateDone'='{0} updated to {1}.'; 'mods.closeGame'='Close the game before installing or updating a mod.'; 'mods.error'='Mod not installed: {0}'; 'mods.updatesAvailable'='{0} mod update(s) available.'; 'mods.open'='Open Mods'
        'mods.cat.achievements'='Achievements'; 'mods.cat.camera'='Camera'; 'mods.cat.fix'='Fix / Tool'
        'mods.localAchievements'='Local Achievements'; 'mods.localAchievementsDesc'='Local achievements with notices and an F7 list. No account or network.'
        'mods.fpDrivecam'='fp-drivecam'; 'mods.fpDrivecamDesc'='Dynamic first-person camera for cars, bikes, boats and aircraft.'
        'mods.simPatch'='VODKA Simulation Patch'; 'mods.simPatchDesc'='Raises the simulation-step cap at low FPS. It does not increase FPS.'
        'mods.requiresRuntime'='Select a LARP/VODKA build with a mods folder.'
        'mods.notSupported'='This build does not load mods from the mods folder. Select LarpCity, LARP or VODKA.'
        'launcher.folder'='Open launcher folder'; 'launcher.folderDesc'='Opens the folder with scripts and configuration.'
        'launcher.logs'='Open logs folder'; 'launcher.logsDesc'='Opens the selected build logs.'
        'launcher.diagnostics'='Export diagnostics'; 'launcher.diagnosticsDesc'='Creates a ZIP with configuration, logs and build info.'
        'launcher.diagnosticsDone'='Diagnostics exported: {0}'
        'launcher.manualUpdate'='Download update ZIP'; 'launcher.manualUpdateDesc'='Saves the latest ZIP to Downloads without closing the launcher.'
        'launcher.manualUpdateDone'='ZIP saved: {0}'
        'launcher.logFilter'='Log filter:'; 'log.all'='All'; 'log.errors'='Errors only'; 'log.warnings'='Errors and warnings'
        'status.build'='Build'; 'status.game'='Game'; 'status.cache'='Cache'; 'status.backup'='Backup'
        'status.open'='OPEN'; 'status.closed'='closed'; 'status.runtimeMissing'='LARP runtime not installed'; 'status.runtimeReady'='LARP runtime ready'
        'status.pagingSystem'='system managed'
        'details.repo'='Repo'; 'details.exe'='Exe'; 'details.commit'='Commit'; 'details.buildInfo'='Build info'; 'details.runtime'='Runtime'
        'details.manifest'='Manifest'; 'details.config'='Config'; 'details.game'='Game'; 'details.bcpack'='BCPack'; 'details.build'='Build'
        'status.missing'='missing'; 'status.exeMissing'='exe missing'; 'status.precompiled'='precompiled build'; 'status.aligned'='aligned'; 'status.exeFromSource'='exe from {0}, source at {1}'
        'msg.selected'='Selected build'; 'msg.checking'='Checking updates...'; 'msg.noUpdates'='No updates available.'
        'msg.updateAvailable'='Update available'; 'msg.buildOK'='Build matches source.'; 'msg.buildNeed'='Rebuild needed'
        'msg.compiling'='Compilation started...'; 'msg.compileDone'='Compilation finished.'; 'msg.compileFail'='Compilation failed'
        'msg.gameOpen'='The game is already open.'; 'msg.gameClosed'='The game is not open.'; 'msg.backupDone'='Backup saved.'
        'msg.cacheCleared'='Caches cleared.'; 'msg.pagingOK'='Paging is sufficient.'; 'msg.pagingNeed'='Paging is insufficient: applying patch.'
        'msg.pagingApplied'='Paging patch applied. Restart the PC to activate it.'
        'msg.launcherNoUrl'='Launcher update URL is not configured.'; 'msg.launcherUpToDate'='Launcher is up to date.'; 'msg.launcherAvailable'='A new launcher version is available.'
        'msg.larpMissing'='LARP runtime is not installed. Use "Install LARP runtime".'; 'msg.larpReady'='LARP runtime is ready.'
        'msg.notForBuild'='This action is not available for this build.'
        'settings.title'='Launcher settings'; 'settings.subtitle'='Launcher paths and updates.'
        'settings.gameDirLabel'='Game folder'; 'settings.gameDirDesc'='The folder that contains game_scarlett_master.exe. Used by both builds.'
        'settings.browse'='Browse...'; 'settings.save'='Save'; 'settings.update'='Check launcher updates'
        'settings.updateDesc'='Checks the launcher update manifest.'
        'settings.pick'='Choose the folder that contains game_scarlett_master.exe.'
        'settings.bcpackLabel'='BCPack tables (Victory/Bogdy)'; 'settings.browseBcpack'='Browse...'; 'settings.clearBcpack'='Clear'
        'settings.bcpackPick'='Choose the BCPack tables file'; 'settings.bcpackDesc'='File for Victory Bogdy 2.x and older (passed as VICTORY_BCPACK_TABLES). Not needed by Bogdy 3.x: the BCPack tables are built into the runtime.'
        'settings.telemetry'='F8 telemetry'
        'settings.telemetryDesc'='F8 shows/hides the compact bar; double F8 switches to extended mode. The bar is click-through, never steals focus, and hides automatically when the game is not in the foreground.'
        'settings.telemetryPos'='Position:'; 'settings.telemetryScale'='Scale:'
        'settings.modMenu'='Mod menu (experimental)'
        'settings.modMenuDesc'='Installs VISE, the Spectre menu, Spectre Estates and the speedometer on every build in the launcher. Default off. Single-player only: do not use it online.'
        'settings.modMenuOn'='Enabled on every build. Restart the game: HOME Spectre menu, INSERT Spectre Estates; the speedometer stays available. Single-player only.'
        'settings.modMenuOff'='Disabled. The speedometer stays available on every build; the menu does not open.'
        'settings.modMenuBusy'='Installing/removing...'
        'settings.modMenuGame'='Close the game before enabling or disabling the mod menu.'
        'settings.modMenuFail'='Mod menu not enabled: {0}'
        'settings.modMenuNoBuild'='Unsupported build: Kelvaroq needs the dedicated VISE hook.'
        'settings.modMenuMissing'='Menu script missing: it will be restored on the next game launch.'
        'settings.modMenuPending'='Installs automatically on the next launch of the selected build.'
        'telemetry.topCenter'='Top center'; 'telemetry.topLeft'='Top left'; 'telemetry.topRight'='Top right'
        'telemetry.bottomCenter'='Bottom center'; 'telemetry.bottomLeft'='Bottom left'; 'telemetry.bottomRight'='Bottom right'
        'msg.bcpackMissing'='This Victory Bogdy version requires the BCPack file. Set it in Settings (Bogdy 3.x does not need it).'
        'msg.clancyNeedsLauncher'='Clancy needs the DirectX 12 Agility SDK and FSR: the automatic download failed. Opening Clancy Launcher: finish its one-time setup and press PLAY.'
        'settings.saved'='Settings saved.'; 'settings.invalid'='Invalid folder: game_scarlett_master.exe not found.'
        'msg.selectGame'='Select the game folder to start.'; 'msg.gameMissing'='Game folder not set. Open Settings.'
        'confirm.installMissing'='The {0} executable is missing. Download or build it now?'
        'msg.exeMissing'='Executable for {0} not found. Use Install/Update build.'
        'msg.precompiled'='Precompiled build: use the installer or release to update it.'
        'msg.precompiledUpdated'='Precompiled build: installed {0} - up to date (latest release {1}).'
        'msg.precompiledNew'='Precompiled build: installed {0} - new release {1} available.'
        'msg.larpClose'='LARP: close it with Alt+F4 or the X. The launcher does not force-close it, to avoid losing the pipeline cache.'
        'msg.closeGameFirst'='Close the game first.'
        'msg.closeForRuntime'='Close {0} before updating the runtime.'
        'msg.closeForUpdate'='Close {0} before updating.'
        'msg.convertNoAssets'='This build does not publish separate AMD and NVIDIA variants.'
        'msg.gpuOnly'='This build supports {0} only: no {1} variant exists.'
        'msg.gpuMismatch'='This build requires {0} hardware, but the detected GPU is {1}. Continue anyway? On AMD use VODKA RDNA.'
        'msg.runtimeInitFailMissing'='Could not initialize the {0} runtime. Missing files: {1}. Details in {2}.'
        'msg.runtimeInitFailLog'='Could not initialize the {0} runtime (exit {1}). Details in {2}.'
        'msg.vodkaShadersMissing'='VODKA cannot start: the shader-replace folder is missing. Use Install on the Build page to repair.'
        'msg.vodkaLaunchFail'='VODKA failed to start (exit {0}). Check {1}.'
        'log.vodkaShadersMissing'='VODKA: shader-replace folder missing, launch blocked.'
        'log.vodkaLaunchFail'='VODKA failed to start (exit {0}). Details in {1}.'
        'confirm.installGpuVariant'='The {1} variant of {0} is not installed. Download it now? Saves, cache and settings stay.'
        'confirm.convertGpu'='Convert {0} to {1} (current {2})? Saves, cache and settings are kept.'
        'log.convertGpu'='Converting {0} GPU runtime to {1}...'
        'log.savesSync'='Saves synced: {0} files ({1})'
        'log.savesAligned'='Saves already aligned for {0}.'
        'log.launchOptionsReset'='Launch options reset: {0}'
        'log.customCloning'='Cloning custom build: {0}...'
        'log.customCloneFail'='Custom build clone failed: {0}'
        'log.customAdded'='Custom build added: {0}'
        'log.customProfile'='Custom build: {1} engine detected for {0}.'
        'log.docMissing'='Missing prerequisites for {0}: {1}'
        'log.kestrelRuntime'='Kestrel: missing {0}. Copy the runtime folder or install a Victory/LARP build.'
        'log.customDeleted'='Custom build removed: {0}'
        'log.bcpackPath'='BCPack: {0}'
        'log.savesImportFail'='Save import failed: {0}'
        'log.savesExportDone'='Saves exported: {0}'
        'log.savesExportFail'='Save export failed: {0}'
        'log.versionFail'='Versions unavailable: {0}'
        'log.buildNeed'='Build needs update: {0}'
        'log.cacheCleared'='Cache cleared: {0} MB'
        'log.releaseInstallFail'='Release installation failed: {0}'
        'log.launcherUpdateFail'='Launcher update failed: {0}'
        'log.launcherAvailable'='Launcher {0} available.'
        'log.compileFail'='Compilation failed ({0}).'
        'log.crashLine'='[CRASH] {0}'
        'log.selected'='Selected build: {0}'
        'log.setup'='Setup: {0} - GPU {1} - BCPack {2}'
        'log.savesImported'='Saves imported into {0} (profile {1}, {2} files, {3}, slot: {4}) -> {5}'
        'log.customExeSet'='Custom build: exe set to {0}'
        'log.sourceReady'='Source ready: {0}'
        'log.savesSyncFail'='Saves sync: {0}'
        'log.ensureFail'='ENSURE download failed: {0}'
        'log.uacFail'='UAC: {0}'
        'log.larpLibsFail'='LARP libraries: {0}'
        'log.zipFail'='ZIP: {0}'
        'saves.scopeAll'='all builds'
        'msg.toolchainMissing'='ENSURE-TOOLCHAIN.ps1 is missing.'
        'msg.runtimeUpdated'='{0} updated to {1}. Saves, cache and settings were preserved.'
        'msg.bogdyUpdated'='{0} updated to {1}. The first launch may take a few minutes to prepare shaders.'
        'msg.viseUpdated'='VISE updated for {0}: {1} -> {2}.'
        'msg.viseAutoUpdated'='VISE updated to version {0} ({1}).'
        'msg.updateFail'='Updating {0} failed: '
        'confirm.toolchain'='Missing prerequisites. Install them now with winget? This may require admin, several GB and a restart. Missing: {0}'
        'confirm.clearCaches'='Clear shaders, pipelines and images for {0}? Saves and settings stay.'
        'confirm.prepare'='Update, rebuild if needed, translate and warm {0}? This can take 15-40 minutes.'
        'confirm.openRelease'='Latest release {0} for {1}. Open the page?'
        'confirm.larpUpdate'='LARP update available: {0} (installed {1}). Update now? Saves, cache and settings stay.'
        'log.crash'='CRASH'; 'log.crashMonitor'='Crash monitor active: {0} log files watched.'
        'log.crashDump'='New crash dump detected: {0}'
        'log.channel'='Update channel {0}: {1}'
        'log.gpuSelected'='GPU {0}: {1}'
        'log.gpuVariantMissing'='{1} variant of {0} is not installed: use "Update build" to download it.'
        'log.version'='Version {0}: {1}'
        'log.ready'='Launcher ready.'
        'log.build'='Build: {0}'
        'log.toolchainDownloaded'='ENSURE-TOOLCHAIN.ps1 downloaded.'
        'log.prereqInstall'='Installing prerequisites (UAC)...'
        'log.downloadLibs'='Downloading FSR/DLSS libraries for {0}...'
        'log.libsReady'='LARP libraries ready: {0} ({1})'
        'log.libsNoFsr'='LARP libraries: bin/fsr folder not found in the ZIP.'
        'log.libsCopied'='Copied {0} runtime folders (fsr/dlss/D3D12/shader-replace) to {1}'
        'log.importDlls'='Importing FSR/DLSS DLLs into {0}...'
        'log.zipExtract'='Extracting build ZIP: {0}'
        'log.latestRelease'='Latest release{0}: {1}'
        'log.upstreamRelease'='Upstream: release {0} available.'
        'log.upstreamAtTag'='Upstream: already at tag {0}.'
        'log.upstreamTagMissing'='Upstream: tag {0} not found locally.'
        'log.upstreamCommits'='Upstream: {0} new commits on origin/main.'
        'log.upstreamNoCommits'='Upstream: no new commits.'
        'log.upstreamFetchFail'='Upstream: fetch failed.'
        'log.upstreamNoGit'='Upstream: git not available.'
        'log.savesMigrated'='Existing saves migrated from {0} to {1}'
        'log.scriptMissing'='Script missing: {0}'
        'log.seriesXMissing'='series-x.cmd missing: using Series S mode.'
        'log.fsrForced'='LARP: FSR 3.1 forced (LARP_FSR_VERSION=3).'
        'log.rebuildStarted'='Rebuild started (translate + warm, {0}).'
        'log.compileRunning'='Compilation already running.'
        'log.manifestMissing'='Cargo.toml missing: build cannot be compiled automatically.'
        'log.customCheckout'='Custom build: checkout tag {0}.'
        'log.customZipTag'='Custom build: tag {0} source downloaded (ZIP).'
        'log.updatingFromChannel'='Updating {0} from channel {1}...'
        'log.customUpdatedTag'='Custom build updated to {0} ({1}).'
        'log.customInstallFail'='Custom build installation failed: {0}'
        'log.installingRelease'='Installing release/tag {0} for {1}...'
        'log.releaseInstalled'='Release {0} installed (precompiled build).'
        'log.releaseSetCompile'='Release {0} set; compilation started.'
        'log.customTagUpdated'='Custom build updated to tag {0}.'
        'log.checkoutFailedBranch'='Checkout of tag {0} failed: using the branch.'
        'log.customBranchUpdated'='Custom build: source updated (branch).'
        'log.customZipUpdated'='Custom build: source updated (ZIP{0}).'
        'log.larpSourceUpdate'='LARP: updating source and recompiling.'
        'log.larpNoGit'='LARP: git not available, using the current source.'
        'log.defenderRequest'='Requesting Defender exclusions (UAC)...'
        'log.downloadRuntime'='Downloading runtime {0}...'
        'log.pagefileScriptMissing'='PATCH-PAGEFILE.ps1 missing.'
        'log.pagingAdmin'='Paging patch: requesting admin...'
        'log.downloading'='Downloading {0}...'
        'log.updated'='{0} updated: {1}'
        'log.noRelease'='No release found.'
        'log.launching'='Launching {0} ({1})...'
        'log.savesMissing'='Saves missing: {0}'
        'log.minixsD3D12'='MiniXS: installing the D3D12 runtime...'
        'log.minixsDlss'='MiniXS: downloading DLSS/Streamline...'
        'log.minixsFsr'='MiniXS: downloading FidelityFX FSR...'
        'log.vodkaRuntimes'='VODKA: downloading D3D12/DLSS/FSR runtimes...'
        'log.runtimeRepair'='Repairing {0} runtimes...'
        'log.vodkaRuntimesFail'='VODKA runtimes were not installed (exit {0}).'
        'log.minixsRuntimes'='MiniXS: checking and installing runtimes...'
        'log.minixsRuntimesFail'='MiniXS runtimes were not installed.'
        'msg.runtimeInitFail'='Could not initialize the {0} runtime. Check your connection and try again.'
        'log.runtimeUpdatedFull'='Runtime {0} updated: {1} ({2})'
        'log.backupConfig'='Previous settings backed up: {0}'
        'log.prepareStarted'='Update & Prepare: started.'
        'log.noBuildLarp'='LARP build not configured.'
        'log.buildCustomReady'='Custom build ready ({0}).'
        'msg.versionFail'='Versions unavailable: '
        'log.releaseCheck'='Release check: {0}'
        'log.exeMissing'='Exe missing: {0}'
        'log.customUpdate'='Custom update: {0}'
        'log.defenderOff'='Exclusions canceled/error: {0}'
        'log.preparePipeline'='Pipeline preparation: {0}'
        'log.prepareEnded'='Update & Prepare: process ended ({0}).'
        'log.windowDrag'='Window drag: {0}'
        'log.launchGame'='Launching {0}: {1}'
        'log.backupStart'='Backup saves...'
        'log.statusTimer'='Status timer: {0}'
        'log.internalError'='Handled internal error: {0}'
        'log.autoBuildTimer'='Auto-build timer: {0}'
        'download.start'='Downloading {0}...'; 'download.done'='Download complete: {0}'
        'download.cancel'='Cancel'; 'download.cancelled'='Download cancelled.'
        'download.shaFail'='The downloaded file does not match the release SHA256.'
    }
}

# ----- Additional strings and friendlier UI labels (2.11.4) -----
$itExtra = @{
    'nav.servers'='Multiplayer'
    'servers.title'='Server multiplayer'
    'servers.desc'='Server pubblici di AmericasM, un programma multiplayer separato. Entra apre AmericasM, che avvia il gioco e si collega da solo con il suo runtime e le sue impostazioni: la build, le opzioni e le mod scelte qui non vengono usate.'
    'servers.refresh'='Aggiorna lista'; 'servers.search'='Cerca:'; 'servers.site'='Vai al sito di AmericasM'; 'servers.join'='Entra'
    'servers.installed'='AmericasM: installato'; 'servers.missing'='AmericasM non risulta installato su questo PC. Il launcher non lo include e non lo scarica: installalo dal suo sito, poi premi Aggiorna lista.'
    'servers.whitelist'='WHITELIST'; 'servers.whitelistTip'='Entra solo chi viene accettato dal server'; 'servers.full'='PIENO'; 'servers.playersTip'='Giocatori / posti'
    'servers.loading'='Carico la lista dei server...'; 'servers.offline'='Lista non raggiungibile. Controlla la connessione, poi premi Aggiorna lista.'; 'servers.answer'='americasm.tech ha risposto con dati che non sono una lista di server. Riprova tra qualche minuto.'
    'servers.none'='Nessun server pubblico online in questo momento.'; 'servers.noMatch'='Nessun server corrisponde alla ricerca.'; 'servers.shown'='{0} server mostrati su {1}.'
    'servers.closeGame'='Chiudi il gioco prima di entrare in un server.'; 'servers.opening'='AmericasM si apre e si collega al server.'; 'servers.openFail'='Impossibile aprire AmericasM.'
    'nav.home'='Home'; 'nav.build'='Scegli build'; 'nav.custom'='Build custom'; 'nav.launch'='Opzioni avvio'; 'nav.optimize'='Ottimizzazione'; 'nav.mods'='Mods'; 'nav.overlay'='Overlay'; 'nav.saves'='Salvataggi'; 'nav.updates'='Aggiornamenti'; 'nav.pipes'='Shader e cache'; 'nav.patch'='Patch sistema'; 'nav.launcher'='Launcher e log'
    'nav.group.game'='GIOCO'; 'nav.group.content'='CONTENUTI'; 'nav.group.advanced'='AVANZATE'
    'overlay.title'='Overlay e HUD'
    'overlay.subtitle'='Telemetria F8, mod menu e tachimetro in gioco. Le impostazioni vengono salvate subito.'
    'overlay.telemetryTitle'='Telemetria'
    'overlay.modMenuTitle'='Mod menu'
    'overlay.speedTitle'='Tachimetro'
    'overlay.speed'='Mostra tachimetro in auto'
    'overlay.speedDesc'='Compare in basso a destra solo quando sei in un veicolo e si nasconde a piedi; durante dialoghi e filmati si dissolve e ricompare quando finiscono. Mentre e'' visibile la barra telemetria resta nascosta. Mostra velocita'', marcia e giri stimati e cambia stile in base al veicolo (auto, moto, velivolo, barca, scooter d''acqua). Si prepara automaticamente su ogni build, anche con il menu disattivato (solo single-player).'
    'overlay.speedUnit'='Unita:'
    'overlay.speedNeedMod'='Tachimetro attivo: viene preparato automaticamente su ogni build, anche con il menu disattivato.'
    'build.subtitle'='Scegli la versione da usare. Se non sai quale scegliere, premi "Setup consigliato" nella Home: seleziona automaticamente la build adatta alla tua GPU.'
    'build.console'='Console:'
    'home.quickSetupDesc'='Rileva la GPU, seleziona la build consigliata (VODKA RDNA per AMD, VODKA per NVIDIA) e prepara la configurazione.'
    'home.stepsTitle'='Come si usa'
    'home.step1'='1. Scegli la build adatta alla tua GPU (es. VODKA RDNA per AMD, VODKA per NVIDIA).'
    'home.step2'='2. Controlla le Opzioni avvio e l''Ottimizzazione: se non sai cosa scegliere, lascia tutto su Auto.'
    'home.step3'='3. Premi AVVIA GIOCO. Usa la ricerca in alto a sinistra per trovare subito una funzione.'
    'home.goBuild'='Scegli build'; 'home.goLaunch'='Opzioni avvio'; 'home.guide'='Guida rapida'
    'search.placeholder'='Cerca funzione...'; 'search.tooltip'='Cerca funzioni (Ctrl+F)'
    'search.noResults'='Nessun risultato. Prova con: build, salvataggi, mod, shader, aggiornamenti.'
    'search.hintPage'='Pagina: {0}'; 'search.resultsTitle'='Funzioni trovate'
    'guide.title'='Guida rapida'
    'guide.body'="Come usare Spectre Launcher VI:`n`n1) Scegli la build nella pagina Build. Il pulsante Setup consigliato in Home rileva la GPU e seleziona quella adatta.`n2) Le Opzioni avvio regolano video e prestazioni; l'Ottimizzazione regola i flag della build. Se non sai cosa cambiare, lascia tutto su Auto o usa i preset.`n3) Premi AVVIA GIOCO: il launcher controlla runtime, salvataggi e crash automaticamente.`n4) Usa la ricerca in alto a sinistra (Ctrl+F) per trovare subito una funzione (es. stream budget, salvataggi, cache, mod menu).`n5) Se qualcosa non parte, apri Launcher e log > Esporta diagnostica e condividi lo ZIP.`n`nNota: il mod menu e' solo per giocatore singolo e si attiva dalla sezione Overlay."
    'launchOptions.desc'='Queste opzioni vengono applicate solo alla build selezionata. Lascia la casella spenta per usare il valore automatico; attivala solo se vuoi cambiare quella voce.'
    'launchOptions.streamBudgetInvalid'='Stream budget non valido: inserisci un numero intero in MB maggiore di zero (es. 2000) oppure disattiva la voce.'
    'launchOptions.unsupported'='Non supportato da questa build'
    'opt.streamBudget'='Stream budget (MB)'; 'opt.antiLag'='Anti-Lag 2 (AMD)'
    'opt.desc.frameRate'='Limite di frame al secondo. Lascia spento per usare il valore del gioco o della build.'
    'opt.desc.streamBudget'='Limite massimo in MB per lo streaming delle texture. Lascia spento per il valore automatico; abbassalo (es. 2000) se la GPU esaurisce la VRAM.'
    'opt.desc.streamBudgetUnsupported'='Questa build non espone uno stream budget: la voce resta disattivata.'
    'opt.desc.displayMode'='Borderless: schermo intero senza bordi (consigliato). Windowed: finestra classica.'
    'opt.desc.resolution'='Risoluzione video, es. 1920x1080. Lascia vuoto per quella automatica.'
    'opt.desc.upscaler'='Tecnica di upscaling: FSR (AMD), DLSS (NVIDIA), XeSS o off. Lascia spento per il default della build.'
    'opt.desc.upscalerMode'='Qualita dell''upscaler: valori piu bassi danno piu FPS ma immagine meno nitida (es. 0.67 = Qualita).'
    'opt.desc.frameGeneration'='Genera frame intermedi per aumentare gli FPS. Metti off se hai problemi di stabilita.'
    'opt.desc.frameGenerator'='Chi genera i frame intermedi: DLSS (NVIDIA), FSR (AMD) o XeSS.'
    'opt.desc.reflex'='NVIDIA Reflex: riduce la latenza di input su schede NVIDIA. Metti off se noti crash.'
    'opt.desc.antiLag'='Anti-Lag 2 di AMD: riduce la latenza su Radeon. Metti off se noti crash o blocchi.'
    'opt.desc.hdr'='Output HDR10: attivalo solo se monitor e Windows HDR sono configurati.'
    'opt.desc.pipelineWorkers'='Numero di thread che preparano le pipeline. Lascia vuoto per il valore automatico.'
    'opt.desc.intro'='Mostra il video introduttivo all''avvio del gioco.'
    'opt.desc.borderless'='Avvia il gioco in finestra senza bordi (Alt+Tab piu rapido).'
    'opt.desc.waveLanes'='Wave lanes degli shader: lascia default salvo indicazioni specifiche.'
    'opt.desc.fsrFgVersion'='Versione FSR Frame Generation: default usa quella della build.'
    'settings.modMenuMissing'='Script del menu mancante: verra'' ripristinato al prossimo avvio del gioco oppure riattiva il toggle.'
    'log.modMenuRepaired'='Script del mod menu ripristinato per {0}.'
    'log.viseUpdating'='Aggiorno VISE per {0}: {1} -> {2}...'
    'log.viseUpdated'='VISE aggiornato per {0}: {1} -> {2}.'
    'log.viseUpdateFail'='Aggiornamento VISE non riuscito per {0}: {1}'
    'log.repoCheckStart'='Controllo disponibilita build native...'
    'log.buildRemovedInactive'='Build nativa rimossa: {0} ({1}).'
    'log.buildRemovedReasonNotFound'='repository non trovato (404)'
    'log.buildRemovedReasonBlocked'='accesso bloccato (DMCA/451)'
    'log.buildRemovedReasonDisabled'='repository disabilitato'
    'log.buildRemovedReasonRemoved'='repository rimosso (410)'
    'msg.buildRemovedInactive'='Build non piu disponibili rimosse dal launcher: {0}.'
    'msg.noBuildsAvailable'='Nessuna build disponibile. Aggiungi una build custom dalla pagina Build custom.'
    'msg.noBuildsStatus'='Nessuna build selezionabile'
    'build.filterGpu'='GPU:'; 'build.filterOs'='Sistema:'; 'build.filterAll'='Tutte'
    'build.filterAmd'='AMD'; 'build.filterNvidia'='NVIDIA'; 'build.filterIntel'='Intel'; 'build.filterWindows'='Windows'; 'build.filterLinux'='Linux'
    'build.filterCount'='{0} build visualizzate su {1}.'; 'build.filterNone'='Nessuna build corrisponde ai filtri selezionati.'
    'build.playablePct'='Giocabile {0}%'; 'build.portwatchPct'='PortWatch {0}%'
    'build.portwatchTip'='PortWatch VI: {0}% - {1} ({2} tester, posizione #{3})'
    'build.portwatchDesc'='Build dalla classifica PortWatch VI'
    'log.portwatchStart'='Controllo la classifica PortWatch e le build GitHub disponibili...'
    'log.portwatchAdded'='Build aggiunte da PortWatch: {0}.'
    'msg.portwatchAdded'='Aggiunte {0} build dalla classifica PortWatch: {1}.'
    'log.portwatchFail'='Classifica PortWatch non disponibile: {0}'
    'build.reachedPlayable'='Giocabile'; 'build.reachedComplete'='Completata'; 'build.reachedWorld'='Nel mondo'; 'build.reachedMenu'='Menu'; 'build.reachedBoots'='Primo frame'; 'build.reachedLoads'='Exe'; 'build.reachedGroundwork'='Base'
    'mods.desc'='Mod curate e catalogo live PortWatch. Il launcher installa e aggiorna le mod nella build; gli aggiornamenti vengono controllati all''avvio.'
    'mods.cat.gameplay'='Gameplay'; 'mods.setupReady'='Setup {0} pronto'; 'mods.openSetup'='Apri setup'
    'mods.homestead'='Homestead'; 'mods.homesteadDesc'='Compra, arreda e vendi 13 case in free roam e adotta un cane o un gatto. Scarica il pacchetto ufficiale e apre il setup: scegli build e salvataggi e installa. Tieni il gioco chiuso.'
    'msg.updatesDisabled'='Aggiornamenti disattivati per {0}: progetto chiuso. La build resta utilizzabile.'
    'status.updatesDisabled'='Aggiornamenti disattivati'
    'mods.search'='Cerca:'; 'mods.category'='Categoria:'; 'mods.catAll'='Tutte le categorie'
    'mods.onlyCompatible'='Solo compatibili con la build'
    'mods.cat.fun'='Fun'; 'mods.cat.other'='Altro'; 'mods.cat.launchers'='Launcher'; 'mods.cat.menus'='Mod menu'; 'mods.cat.hooks'='Hook'; 'mods.cat.graphics'='Grafica'; 'mods.cat.fixes'='Fix'; 'mods.cat.multiplayer'='Multiplayer'
    'mods.curatedTitle'='Mod curate'
    'mods.portwatchTitle'='Catalogo PortWatch'
    'mods.portwatchLoading'='Catalogo PortWatch in caricamento...'
    'mods.portwatchEmpty'='Nessuna mod PortWatch corrisponde ai filtri.'
    'mods.portwatchShown'='{0} mod mostrate su {1} ({2} compatibili con {3})'
    'mods.portwatchCompat'='Compatibile con {0}'
    'mods.portwatchNoCompat'='Non compatibile con {0}'
    'mods.portwatchUnknown'='Compatibilita non segnalata'
    'mods.repoOnly'='Apri repository per installare'
    'mods.portwatchSource'='Catalogo live dalle API PortWatch'
}
$enExtra = @{
    'nav.servers'='Multiplayer'
    'servers.title'='Multiplayer servers'
    'servers.desc'='Public servers of AmericasM, a separate multiplayer program. Join opens AmericasM, which starts the game and connects by itself with its own runtime and settings: the build, options and mods chosen here are not used.'
    'servers.refresh'='Refresh list'; 'servers.search'='Search:'; 'servers.site'='Go to the AmericasM website'; 'servers.join'='Join'
    'servers.installed'='AmericasM: installed'; 'servers.missing'='AmericasM does not appear to be installed on this PC. The launcher does not include or download it: install it from its website, then press Refresh list.'
    'servers.whitelist'='WHITELIST'; 'servers.whitelistTip'='Only players accepted by the server can join'; 'servers.full'='FULL'; 'servers.playersTip'='Players / places'
    'servers.loading'='Loading the server list...'; 'servers.offline'='The list could not be reached. Check your connection, then press Refresh list.'; 'servers.answer'='americasm.tech answered with data that is not a server list. Try again in a few minutes.'
    'servers.none'='No public servers are online right now.'; 'servers.noMatch'='No server matches the search.'; 'servers.shown'='{0} of {1} servers shown.'
    'servers.closeGame'='Close the game before joining a server.'; 'servers.opening'='AmericasM is opening and will connect to the server.'; 'servers.openFail'='AmericasM could not be opened.'
    'nav.home'='Home'; 'nav.build'='Choose build'; 'nav.custom'='Custom builds'; 'nav.launch'='Launch options'; 'nav.optimize'='Optimization'; 'nav.mods'='Mods'; 'nav.overlay'='Overlay'; 'nav.saves'='Saves'; 'nav.updates'='Updates'; 'nav.pipes'='Shaders & cache'; 'nav.patch'='System patch'; 'nav.launcher'='Launcher & logs'
    'nav.group.game'='GAME'; 'nav.group.content'='CONTENT'; 'nav.group.advanced'='ADVANCED'
    'overlay.title'='Overlay & HUD'
    'overlay.subtitle'='F8 telemetry, mod menu and in-game speedometer. Settings are saved immediately.'
    'overlay.telemetryTitle'='Telemetry'
    'overlay.modMenuTitle'='Mod menu'
    'overlay.speedTitle'='Speedometer'
    'overlay.speed'='Show in-vehicle speedometer'
    'overlay.speedDesc'='Appears at the bottom-right only while you are in a vehicle and hides on foot; during dialogues and cutscenes it fades out and returns when they end. While it is visible the telemetry bar stays hidden. Shows speed, gear and estimated RPM and adapts its style to the vehicle type (car, motorcycle, aircraft, boat, jet ski). Prepared automatically on every build, even with the mod menu off (single-player only).'
    'overlay.speedUnit'='Unit:'
    'overlay.speedNeedMod'='Speedometer enabled: it is prepared automatically on every build, even with the menu off.'
    'build.subtitle'='Choose which version to use. If unsure, press "Recommended setup" on Home: it selects the build that fits your GPU automatically.'
    'build.console'='Console:'
    'home.quickSetupDesc'='Detects the GPU, selects the recommended build (VODKA RDNA for AMD, VODKA for NVIDIA) and prepares the setup.'
    'home.stepsTitle'='How to use'
    'home.step1'='1. Choose the build for your GPU (e.g. VODKA RDNA for AMD, VODKA for NVIDIA).'
    'home.step2'='2. Check Launch options and Optimization: if unsure, leave everything on Auto.'
    'home.step3'='3. Press LAUNCH GAME. Use the search box on the top left to find any feature quickly.'
    'home.goBuild'='Choose build'; 'home.goLaunch'='Launch options'; 'home.guide'='Quick guide'
    'search.placeholder'='Search features...'; 'search.tooltip'='Search features (Ctrl+F)'
    'search.noResults'='No results. Try: build, saves, mod, shader, updates.'
    'search.hintPage'='Page: {0}'; 'search.resultsTitle'='Matching features'
    'guide.title'='Quick guide'
    'guide.body'="How to use Spectre Launcher VI:`n`n1) Choose a build on the Build page. The Recommended setup button on Home detects your GPU and picks the right one.`n2) Launch options control video and performance; Optimization controls build flags. If unsure, leave everything on Auto or use the presets.`n3) Press LAUNCH GAME: the launcher handles runtime, saves and crash checks automatically.`n4) Use the search box on the top left (Ctrl+F) to find any feature quickly (e.g. stream budget, saves, cache, mod menu).`n5) If something fails, open Launcher & logs > Export diagnostics and share the ZIP.`n`nNote: the mod menu is single-player only and is enabled from the Overlay section."
    'launchOptions.desc'='These options apply to the selected build only. Leave the checkbox off to use the automatic/default value; turn it on only to change that option.'
    'launchOptions.streamBudgetInvalid'='Invalid stream budget: enter a whole number in MB greater than zero (e.g. 2000) or turn the option off.'
    'launchOptions.unsupported'='Not supported by this build'
    'opt.streamBudget'='Stream budget (MB)'; 'opt.antiLag'='Anti-Lag 2 (AMD)'
    'opt.desc.frameRate'='Frame rate cap. Leave off to use the game or build default.'
    'opt.desc.streamBudget'='Maximum MB for texture streaming. Leave off for the automatic value; lower it (e.g. 2000) if the GPU runs out of VRAM.'
    'opt.desc.streamBudgetUnsupported'='This build does not expose a stream budget: the option stays disabled.'
    'opt.desc.displayMode'='Borderless: fullscreen without borders (recommended). Windowed: classic window.'
    'opt.desc.resolution'='Video resolution, e.g. 1920x1080. Leave empty for automatic.'
    'opt.desc.upscaler'='Upscaling method: FSR (AMD), DLSS (NVIDIA), XeSS or off. Leave off for the build default.'
    'opt.desc.upscalerMode'='Upscaler quality: lower values give more FPS but a softer image (0.67 = Quality).'
    'opt.desc.frameGeneration'='Generates intermediate frames for higher FPS. Turn off if you see instability.'
    'opt.desc.frameGenerator'='Who generates intermediate frames: DLSS (NVIDIA), FSR (AMD) or XeSS.'
    'opt.desc.reflex'='NVIDIA Reflex: lowers input latency on NVIDIA cards. Turn off if you see crashes.'
    'opt.desc.antiLag'='AMD Anti-Lag 2: lowers latency on Radeon cards. Turn off if you see crashes or freezes.'
    'opt.desc.hdr'='HDR10 output: enable only if monitor and Windows HDR are configured.'
    'opt.desc.pipelineWorkers'='Number of threads preparing pipelines. Leave empty for automatic.'
    'opt.desc.intro'='Shows the intro video at game start.'
    'opt.desc.borderless'='Starts the game in a borderless window (faster Alt+Tab).'
    'opt.desc.waveLanes'='Shader wave lanes: leave default unless you have specific instructions.'
    'opt.desc.fsrFgVersion'='FSR Frame Generation version: default uses the build default.'
    'settings.modMenuMissing'='Menu script missing: it will be restored on next game launch, or toggle the switch again.'
    'log.modMenuRepaired'='Mod menu script restored for {0}.'
    'log.viseUpdating'='Updating VISE for {0}: {1} -> {2}...'
    'log.viseUpdated'='VISE updated for {0}: {1} -> {2}.'
    'log.viseUpdateFail'='VISE update failed for {0}: {1}'
    'log.repoCheckStart'='Checking native build availability...'
    'log.buildRemovedInactive'='Native build removed: {0} ({1}).'
    'log.buildRemovedReasonNotFound'='repository not found (404)'
    'log.buildRemovedReasonBlocked'='access blocked (DMCA/451)'
    'log.buildRemovedReasonDisabled'='repository disabled'
    'log.buildRemovedReasonRemoved'='repository removed (410)'
    'msg.buildRemovedInactive'='Unavailable builds were removed from the launcher: {0}.'
    'msg.noBuildsAvailable'='No builds available. Add a custom build from the Custom builds page.'
    'msg.noBuildsStatus'='No build selectable'
    'build.filterGpu'='GPU:'; 'build.filterOs'='System:'; 'build.filterAll'='All'
    'build.filterAmd'='AMD'; 'build.filterNvidia'='NVIDIA'; 'build.filterIntel'='Intel'; 'build.filterWindows'='Windows'; 'build.filterLinux'='Linux'
    'build.filterCount'='{0} of {1} builds shown.'; 'build.filterNone'='No builds match the selected filters.'
    'build.playablePct'='Playable {0}%'; 'build.portwatchPct'='PortWatch {0}%'
    'build.portwatchTip'='PortWatch VI: {0}% - {1} ({2} testers, rank #{3})'
    'build.portwatchDesc'='Build from the PortWatch VI leaderboard'
    'log.portwatchStart'='Checking the PortWatch leaderboard and available GitHub builds...'
    'log.portwatchAdded'='Builds added from PortWatch: {0}.'
    'msg.portwatchAdded'='Added {0} builds from the PortWatch leaderboard: {1}.'
    'log.portwatchFail'='PortWatch leaderboard unavailable: {0}'
    'build.reachedPlayable'='Playable'; 'build.reachedComplete'='Complete'; 'build.reachedWorld'='In the world'; 'build.reachedMenu'='Menu'; 'build.reachedBoots'='First frame'; 'build.reachedLoads'='Exe'; 'build.reachedGroundwork'='Groundwork'
    'mods.desc'='Curated mods and live PortWatch catalogue. The launcher installs and updates files in the build; updates are checked at startup.'
    'mods.cat.gameplay'='Gameplay'; 'mods.setupReady'='Setup {0} ready'; 'mods.openSetup'='Open setup'
    'mods.homestead'='Homestead'; 'mods.homesteadDesc'='Buy, furnish and sell 13 homes in free roam and adopt a dog or cat. Downloads the official package and opens setup: pick your build and saves, then install. Keep the game closed.'
    'msg.updatesDisabled'='Updates disabled for {0}: project closed. The build remains usable.'
    'status.updatesDisabled'='Updates disabled'
    'mods.search'='Search:'; 'mods.category'='Category:'; 'mods.catAll'='All categories'
    'mods.onlyCompatible'='Only compatible with this build'
    'mods.cat.fun'='Fun'; 'mods.cat.other'='Other'; 'mods.cat.launchers'='Launchers'; 'mods.cat.menus'='Mod menus'; 'mods.cat.hooks'='Hooks'; 'mods.cat.graphics'='Graphics'; 'mods.cat.fixes'='Fixes'; 'mods.cat.multiplayer'='Multiplayer'
    'mods.curatedTitle'='Curated mods'
    'mods.portwatchTitle'='PortWatch catalogue'
    'mods.portwatchLoading'='Loading PortWatch catalogue...'
    'mods.portwatchEmpty'='No PortWatch mod matches the filters.'
    'mods.portwatchShown'='{0} mods shown of {1} ({2} compatible with {3})'
    'mods.portwatchCompat'='Compatible with {0}'
    'mods.portwatchNoCompat'='Not compatible with {0}'
    'mods.portwatchUnknown'='Compatibility not reported'
    'mods.repoOnly'='Open repository to install'
    'mods.portwatchSource'='Live catalogue from the PortWatch API'
}
foreach ($k in $itExtra.Keys) { $script:i18n.it[$k] = $itExtra[$k] }
foreach ($k in $enExtra.Keys) { $script:i18n.en[$k] = $enExtra[$k] }

function T([string]$key) {
    $d = $script:i18n[$script:lang]
    if ($d -and $d.ContainsKey($key)) { return $d[$key] }
    return $key
}
function Test-LogVisible([string]$line) {
    if ($script:logFilter -eq 'all') { return $true }
    if ($line -match '(?i)\[CRASH\]|error|errore|failed|fallit|exception|fatal') { return $true }
    if ($script:logFilter -eq 'warnings' -and $line -match '(?i)warn|warning|avvis') { return $true }
    return $false
}
function Format-LogEntry($entry) {
    if (-not $entry) { return '' }
    if ($entry.Key) {
        $tmpl = T $entry.Key
        if ($entry.Args -and @($entry.Args).Count -gt 0) {
            try { return ($tmpl -f @($entry.Args)) } catch { return $tmpl }
        }
        return $tmpl
    }
    return [string]$entry.Text
}
function Refresh-LogView {
    if (-not $ui.Log) { return }
    $lines = @()
    foreach ($entry in $script:logAll) {
        $text = Format-LogEntry $entry
        $line = if ($entry.Time) { '[' + $entry.Time + '] ' + $text } else { $text }
        if (Test-LogVisible $line) { $lines += $line }
    }
    $ui.Log.Text = ($lines -join "`r`n")
    if ($ui.Log.Text) { $ui.Log.AppendText("`r`n") }
    $ui.Log.ScrollToEnd()
}
function Add-LogEntry([string]$key, [object[]]$fmtArgs, [string]$text) {
    $entry = [pscustomobject]@{
        Time = (Get-Date -Format 'HH:mm:ss')
        Key = $key
        Args = @($fmtArgs)
        Text = $text
    }
    $script:logAll += $entry
    if ($script:logAll.Count -gt 2000) { $script:logAll = @($script:logAll | Select-Object -Last 2000) }
    $line = '[' + $entry.Time + '] ' + (Format-LogEntry $entry)
    if (Test-LogVisible $line) {
        $ui.Log.AppendText($line + "`r`n")
        $ui.Log.ScrollToEnd()
    }
}
function Add-Log([string]$m) { Add-LogEntry '' @() $m }
function Add-LogT([string]$key, [object[]]$fmtArgs = @()) { Add-LogEntry $key $fmtArgs '' }
function Set-Bar([double]$v) { $ui.Bar.Value = [Math]::Min(100, [Math]::Max(0, $v)) }
function Pump { try { $win.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Background, [Action]{}) } catch { } }

# Avvio processi senza console: la finestra viene nascosta via .NET,
# senza flag "hidden" sulla riga di comando (meno avvisi degli antivirus).
function Start-HiddenProcess([string]$fileName, [string]$arguments = '', [string]$workDir = '', [switch]$Wait) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $fileName
    $psi.Arguments = $arguments
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
    if ($workDir) { $psi.WorkingDirectory = $workDir }
    $proc = [System.Diagnostics.Process]::Start($psi)
    if ($Wait) { $proc.WaitForExit() }
    return $proc
}
function Start-HiddenPowerShell([string]$arguments, [string]$workDir = '', [switch]$Wait) {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    return (Start-HiddenProcess $ps $arguments $workDir -Wait:$Wait)
}
function Get-DetectedGpuVendor {
    try {
        $names = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { [string]$_.Name })
        if (@($names | Where-Object { $_ -match '(?i)nvidia|geforce|rtx|gtx' }).Count -gt 0) { return 'nvidia' }
        if (@($names | Where-Object { $_ -match '(?i)amd|radeon|rx ' }).Count -gt 0) { return 'amd' }
    } catch { }
    return ''
}

function Close-Notification($border) {
    if (-not $border) { return }
    foreach ($k in @($script:toasts.Keys)) {
        $st = $script:toasts[$k]
        if ($st -and $st.Border -eq $border) {
            try { $st.Timer.Stop() } catch { }
            $script:toasts.Remove($k)
        }
    }
    try { [void]$ui.ToastStack.Children.Remove($border) } catch { }
}

function Show-Notification([string]$title, [string]$message, [string]$type = 'info', [int]$seconds = 6, [string]$actionText = '', [scriptblock]$action = $null) {
    if (-not $ui.ToastStack) { Add-Log ("$title - $message"); return }
    $color = switch ([string]$type) {
        'success' { '#4CD964' }
        'warning' { '#FFB15C' }
        'error' { '#FF5C5C' }
        default { '#FF3D8B' }
    }
    $brush = [System.Windows.Media.BrushConverter]::new().ConvertFromString($color)
    $border = New-Object System.Windows.Controls.Border
    $border.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F21B1730')
    $border.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#44FFFFFF')
    $border.BorderThickness = '1'
    $border.CornerRadius = '12'
    $border.Padding = '12,10'
    $border.Margin = '0,0,0,8'
    $border.Width = 380
    $border.RenderTransform = New-Object System.Windows.Media.TranslateTransform(24, 0)
    $border.Opacity = 0
    $grid = New-Object System.Windows.Controls.Grid
    $r1 = New-Object System.Windows.Controls.RowDefinition
    $r2 = New-Object System.Windows.Controls.RowDefinition
    $r2.Height = [System.Windows.GridLength]::Auto
    $grid.RowDefinitions.Add($r1)
    $grid.RowDefinitions.Add($r2)
    $content = New-Object System.Windows.Controls.Grid
    $c1 = New-Object System.Windows.Controls.ColumnDefinition
    $c1.Width = [System.Windows.GridLength]::new(4, [System.Windows.GridUnitType]::Pixel)
    $c2 = New-Object System.Windows.Controls.ColumnDefinition
    $c3 = New-Object System.Windows.Controls.ColumnDefinition
    $c3.Width = [System.Windows.GridLength]::Auto
    $content.ColumnDefinitions.Add($c1)
    $content.ColumnDefinitions.Add($c2)
    $content.ColumnDefinitions.Add($c3)
    $accent = New-Object System.Windows.Controls.Border
    $accent.Background = $brush
    $accent.CornerRadius = '2'
    $accent.Margin = '0,0,10,0'
    [System.Windows.Controls.Grid]::SetColumn($accent, 0)
    [void]$content.Children.Add($accent)
    $stack = New-Object System.Windows.Controls.StackPanel
    [System.Windows.Controls.Grid]::SetColumn($stack, 1)
    [void]$content.Children.Add($stack)
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $title
    $t.FontWeight = 'Bold'
    $t.FontSize = 13
    $t.TextWrapping = 'Wrap'
    $t.Foreground = [System.Windows.Media.Brushes]::White
    $m = New-Object System.Windows.Controls.TextBlock
    $m.Text = $message
    $m.FontSize = 11.5
    $m.TextWrapping = 'Wrap'
    $m.Margin = '0,3,0,0'
    $m.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CFCBE6')
    [void]$stack.Children.Add($t)
    [void]$stack.Children.Add($m)
    if ($actionText -and $action) {
        $btn = New-Object System.Windows.Controls.Button
        $btn.Style = $win.FindResource('Btn')
        $btn.Content = $actionText
        $btn.Height = 28
        $btn.FontSize = 11
        $btn.HorizontalAlignment = 'Left'
        $btn.Margin = '0,8,0,0'
        $handler = { try { & $action } catch { }; Close-Notification $border }.GetNewClosure()
        $btn.Add_Click($handler)
        [void]$stack.Children.Add($btn)
    }
    $close = New-Object System.Windows.Controls.Button
    $close.Style = $win.FindResource('TitleBtn')
    $close.Content = [char]0xE8BB
    $close.Width = 24
    $close.Height = 22
    $close.VerticalAlignment = 'Top'
    [System.Windows.Controls.Grid]::SetColumn($close, 2)
    [void]$content.Children.Add($close)
    $bar = New-Object System.Windows.Controls.ProgressBar
    $bar.Style = $win.FindResource('Bar')
    $bar.Height = 3
    $bar.Margin = '0,10,0,0'
    $bar.Foreground = $brush
    $bar.Minimum = 0
    $bar.Maximum = 100
    $bar.Value = 100
    [System.Windows.Controls.Grid]::SetRow($content, 0)
    [System.Windows.Controls.Grid]::SetRow($bar, 1)
    [void]$grid.Children.Add($content)
    [void]$grid.Children.Add($bar)
    $border.Child = $grid
    while ($ui.ToastStack.Children.Count -ge 4) { $ui.ToastStack.Children.RemoveAt(0) }
    [void]$ui.ToastStack.Children.Add($border)
    $fade = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(180)))
    $border.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fade)
    $slide = New-Object System.Windows.Media.Animation.DoubleAnimation(24, 0, [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(220)))
    $border.RenderTransform.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $slide)
    $total = [Math]::Max(1500, $seconds * 1000)
    $toastState = @{ Remaining = $total }
    $script:toastSeq = [int]$script:toastSeq + 1
    $id = $script:toastSeq
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(100)
    $script:toasts[$id] = @{ Timer = $timer; Border = $border; State = $toastState }
    $toastsRef = $script:toasts
    $timer.Add_Tick({
        $st = $toastsRef[$id]
        if (-not $st) { $timer.Stop(); return }
        $st.State.Remaining -= 100
        if ($st.State.Remaining -le 0) { $timer.Stop(); Close-Notification $border; return }
        $bar.Value = [Math]::Max(0, ($st.State.Remaining / $total) * 100)
    }.GetNewClosure())
    $closeHandler = { $timer.Stop(); Close-Notification $border }.GetNewClosure()
    $close.Add_Click($closeHandler)
    $timer.Start()
    return $border
}

function Show-Confirm([string]$title, [string]$message, [string]$yesText = '', [string]$noText = '', [string]$cancelText = '') {
    if (-not $ui.ModalHost) { return 'No' }
    if (-not $yesText) { $yesText = T 'common.yes' }
    if (-not $noText) { $noText = T 'common.no' }
    $ui.ModalContent.Children.Clear()
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $title
    $t.FontWeight = 'Bold'
    $t.FontSize = 17
    $t.Foreground = [System.Windows.Media.Brushes]::White
    $t.TextWrapping = 'Wrap'
    [void]$ui.ModalContent.Children.Add($t)
    $m = New-Object System.Windows.Controls.TextBlock
    $m.Text = $message
    $m.FontSize = 12
    $m.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CFCBE6')
    $m.TextWrapping = 'Wrap'
    $m.Margin = '0,10,0,0'
    [void]$ui.ModalContent.Children.Add($m)
    $buttons = New-Object System.Windows.Controls.StackPanel
    $buttons.Orientation = 'Horizontal'
    $buttons.HorizontalAlignment = 'Right'
    $buttons.Margin = '0,18,0,0'
    $script:modalState.Result = ''
    $script:modalFrame = New-Object System.Windows.Threading.DispatcherFrame
    $modalState = $script:modalState
    $modalFrame = $script:modalFrame
    $uiRef = $ui
    $yes = New-Object System.Windows.Controls.Button
    $yes.Style = $win.FindResource('Primary')
    $yes.Content = $yesText
    $yes.Width = 120
    $yes.Height = 36
    $yes.FontSize = 12
    $yes.HorizontalContentAlignment = 'Center'
    $yes.Margin = '0,0,8,0'
    $no = New-Object System.Windows.Controls.Button
    $no.Style = $win.FindResource('Btn')
    $no.Content = $noText
    $no.Width = 110
    $no.Height = 36
    $no.FontSize = 12
    $no.HorizontalContentAlignment = 'Center'
    $no.Margin = '0,0,8,0'
    $yesHandler = { $modalState.Result = 'Yes'; $uiRef.ModalHost.Visibility = 'Collapsed'; $modalFrame.Continue = $false }.GetNewClosure()
    $noHandler = { $modalState.Result = 'No'; $uiRef.ModalHost.Visibility = 'Collapsed'; $modalFrame.Continue = $false }.GetNewClosure()
    $yes.Add_Click($yesHandler)
    $no.Add_Click($noHandler)
    [void]$buttons.Children.Add($yes)
    [void]$buttons.Children.Add($no)
    if ($cancelText) {
        $cancel = New-Object System.Windows.Controls.Button
        $cancel.Style = $win.FindResource('Btn')
        $cancel.Content = $cancelText
        $cancel.Width = 110
        $cancel.Height = 36
        $cancel.FontSize = 12
        $cancel.HorizontalContentAlignment = 'Center'
        $cancelHandler = { $modalState.Result = 'Cancel'; $uiRef.ModalHost.Visibility = 'Collapsed'; $modalFrame.Continue = $false }.GetNewClosure()
        $cancel.Add_Click($cancelHandler)
        [void]$buttons.Children.Add($cancel)
    }
    [void]$ui.ModalContent.Children.Add($buttons)
    $ui.ModalHost.Visibility = 'Visible'
    try {
        [System.Windows.Threading.Dispatcher]::PushFrame($script:modalFrame)
    } finally {
        $ui.ModalHost.Visibility = 'Collapsed'
    }
    return [string]$script:modalState.Result
}

function Show-Info([string]$title, [string]$message, [string]$okText = '') {
    if (-not $ui.ModalHost) { return }
    if (-not $okText) { $okText = T 'common.ok' }
    $ui.ModalContent.Children.Clear()
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $title
    $t.FontWeight = 'Bold'
    $t.FontSize = 17
    $t.Foreground = [System.Windows.Media.Brushes]::White
    $t.TextWrapping = 'Wrap'
    [void]$ui.ModalContent.Children.Add($t)
    $sv = New-Object System.Windows.Controls.ScrollViewer
    $sv.MaxHeight = 430
    $sv.VerticalScrollBarVisibility = 'Auto'
    $sv.Margin = '0,10,0,0'
    $m = New-Object System.Windows.Controls.TextBlock
    $m.Text = $message
    $m.FontSize = 12
    $m.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CFCBE6')
    $m.TextWrapping = 'Wrap'
    $sv.Content = $m
    [void]$ui.ModalContent.Children.Add($sv)
    $buttons = New-Object System.Windows.Controls.StackPanel
    $buttons.Orientation = 'Horizontal'
    $buttons.HorizontalAlignment = 'Right'
    $buttons.Margin = '0,16,0,0'
    $ok = New-Object System.Windows.Controls.Button
    $ok.Style = $win.FindResource('Primary')
    $ok.Content = $okText
    $ok.Width = 120
    $ok.Height = 36
    $ok.FontSize = 12
    $ok.HorizontalContentAlignment = 'Center'
    [void]$buttons.Children.Add($ok)
    [void]$ui.ModalContent.Children.Add($buttons)
    $script:modalState.Result = 'OK'
    $script:modalFrame = New-Object System.Windows.Threading.DispatcherFrame
    $modalState = $script:modalState
    $modalFrame = $script:modalFrame
    $uiRef = $ui
    $ok.Add_Click({ $modalState.Result = 'OK'; $uiRef.ModalHost.Visibility = 'Collapsed'; $modalFrame.Continue = $false }.GetNewClosure())
    $ui.ModalHost.Visibility = 'Visible'
    try { [System.Windows.Threading.Dispatcher]::PushFrame($script:modalFrame) } finally { $ui.ModalHost.Visibility = 'Collapsed' }
}

function Show-Guide {
    Show-Info (T 'guide.title') (T 'guide.body')
}

function Invoke-DownloadWithProgress([string]$url, [string]$outFile, [string]$label, [string]$expectedSha = '') {
    $dir = Split-Path -Parent $outFile
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    Add-LogT 'download.start' @($label)
    $total = 0
    try {
        $head = Invoke-WebRequest -Uri $url -Method Head -UseBasicParsing -TimeoutSec 15
        if ($head.Headers['Content-Length']) { $total = [long]$head.Headers['Content-Length'] }
    } catch { }
    $job = Start-Job -ScriptBlock {
        param($u, $o)
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $u -OutFile $o -UseBasicParsing -TimeoutSec 900
    } -ArgumentList $url, $outFile
    $script:activeDownloadJob = $job
    $script:downloadCancelled = $false
    $script:downloadState = @{ Cancelled = $false }
    $ds = $script:downloadState
    $toast = Show-Notification (T 'app.title') ((T 'download.start') -f $label) 'info' 300 (T 'download.cancel') {
        $script:downloadState.Cancelled = $true
        $script:downloadCancelled = $true
        if ($script:activeDownloadJob) { Stop-Job $script:activeDownloadJob -ErrorAction SilentlyContinue }
    }
    $frame = New-Object System.Windows.Threading.DispatcherFrame
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(250)
    $timer.Add_Tick({
        if ($ds.Cancelled) {
            if ($script:activeDownloadJob) { Stop-Job $script:activeDownloadJob -ErrorAction SilentlyContinue }
            $timer.Stop()
            $frame.Continue = $false
            return
        }
        if ($job.State -in @('Completed', 'Failed', 'Stopped')) {
            $timer.Stop()
            $frame.Continue = $false
            return
        }
        try {
            $item = Get-Item -LiteralPath $outFile -ErrorAction SilentlyContinue
            if ($item -and $total -gt 0) { Set-Bar ([Math]::Min(99, (100 * $item.Length / $total))) }
            elseif ($item) { Set-Bar 50 }
        } catch { }
    }.GetNewClosure())
    $timer.Start()
    try {
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)
    } finally {
        $timer.Stop()
        if ($toast) { Close-Notification $toast }
        $script:activeDownloadJob = $null
    }
    $err = $null
    try { Receive-Job $job -ErrorAction Stop | Out-Null } catch { $err = $_ }
    $state = $job.State
    Remove-Job $job -Force -ErrorAction SilentlyContinue
    if ($script:downloadCancelled) { throw (T 'download.cancelled') }
    if ($state -eq 'Failed' -or $err) { throw ($(if ($err) { $err.Exception.Message } else { 'download failed' })) }
    if (-not (Test-Path -LiteralPath $outFile)) { throw 'download failed' }
    if ($expectedSha) {
        $got = (Get-FileHash -LiteralPath $outFile -Algorithm SHA256).Hash
        if ($got -ne $expectedSha.ToUpperInvariant()) {
            Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue
            throw (T 'download.shaFail')
        }
    }
    Set-Bar 100
    Add-LogT 'download.done' @($label)
    Set-Bar 0
}

# --- Monitor crash: legge i log della build selezionata (default e custom) ---
function Get-CrashLogFiles($b) {
    $homePath = Get-HomePath $b
    if (-not $homePath -or -not (Test-Path -LiteralPath $homePath)) { return @() }
    $files = New-Object System.Collections.Generic.List[string]
    foreach ($rel in @('logs\play.log', 'logs\system.log')) {
        $p = Join-Path $homePath $rel
        if (Test-Path -LiteralPath $p) { [void]$files.Add($p) }
    }
    $repoPath = Get-RepoPath $b
    if ($repoPath -and $repoPath -ne $homePath) {
        foreach ($rel in @('logs\play.log', 'logs\system.log')) {
            $p = Join-Path $repoPath $rel
            if (Test-Path -LiteralPath $p) { [void]$files.Add($p) }
        }
    }
    if ($b.data) {
        $dataDir = Join-Path $homePath ([string]$b.data)
        if (Test-Path -LiteralPath $dataDir) {
            foreach ($prof in @(Get-ChildItem -LiteralPath $dataDir -Directory -Force -ErrorAction SilentlyContinue)) {
                $cr = Join-Path $prof.FullName 'crashes.log'
                if (Test-Path -LiteralPath $cr) { [void]$files.Add($cr) }
                $temp = Join-Path $prof.FullName 'temp'
                if (Test-Path -LiteralPath $temp) {
                    $dumps = @(Get-ChildItem -LiteralPath $temp -File -Filter '*.crash.log' -ErrorAction SilentlyContinue |
                        Sort-Object LastWriteTime -Descending | Select-Object -First 10)
                    foreach ($d in $dumps) { [void]$files.Add($d.FullName) }
                }
            }
        }
    }
    return @($files | Select-Object -Unique)
}

function Read-CrashAppend([string]$path, [long]$offset) {
    $fs = $null
    try {
        $fs = [System.IO.File]::Open($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $len = $fs.Length
        if ($offset -ge $len) { return @{ Text = ''; Offset = $len; Ok = $true } }
        [void]$fs.Seek($offset, [System.IO.SeekOrigin]::Begin)
        $count = [int][Math]::Min(($len - $offset), 1048576)
        $buf = New-Object byte[] $count
        $read = $fs.Read($buf, 0, $count)
        return @{ Text = [System.Text.Encoding]::UTF8.GetString($buf, 0, $read); Offset = ($offset + $read); Ok = $true }
    } catch {
        return @{ Text = ''; Offset = $offset; Ok = $false }
    } finally {
        if ($fs) { $fs.Dispose() }
    }
}

function Test-CrashLine([string]$line) {
    if ([string]::IsNullOrWhiteSpace($line)) { return $false }
    if ($line -match '^\s*#\d+\s') { return $false }
    if ($line -match '^\s*dump:') { return $false }
    # Messaggi INFO di LarpCity sui workaround: non sono crash.
    if ($line -match '(?i)workaround|left out|compiler crashing.*caught') { return $false }
    return [bool]($line -match '(?i)host GPU failure|device removed|out of memory|panicked at|fatal error|unhandled exception|assertion failed|0x(?:8|c)[0-9a-f]{7}(?![0-9a-f])')
}

function Format-CrashLine([string]$line) {
    $s = ($line.Trim() -replace "`e\[[0-9;]*[A-Za-z]", '' -replace '[ \t]{2,}', ' ')
    if (-not $s) { return '' }
    $codes = @([regex]::Matches($s, '(?i)0x(?:8|c)[0-9a-f]{7}(?![0-9a-f])') | ForEach-Object { '0x' + $_.Value.Substring(2).ToUpperInvariant() } | Select-Object -Unique)
    $msg = ''
    $m = [regex]::Match($s, '(?i)(host GPU failure|device removed|out of memory|panicked at|fatal error|unhandled exception|assertion failed)[^;]{0,260}')
    if ($m.Success) { $msg = $m.Value.Trim() }
    if (-not $msg) {
        $msg = ($s -split ';')[0].Trim()
        if ($msg.Length -gt 280) { $msg = $msg.Substring(0, 280) + '...' }
    }
    if ($codes.Count -gt 0) {
        $extra = @()
        foreach ($c in $codes) { if ($msg -notmatch [regex]::Escape($c)) { $extra += $c } }
        if ($extra.Count -gt 0) { $msg += ' [' + ($extra -join ', ') + ']' }
    }
    return $msg
}

function Reset-CrashWatch {
    $script:crashWatch = @{}
    $script:crashWatchBuild = [string]$script:buildId
    $script:crashBaseline = $true
}

function Update-CrashMonitor {
    $b = Get-Build
    if (-not $b) { return }
    if ($script:crashWatchBuild -ne [string]$script:buildId) { Reset-CrashWatch }
    $files = @(Get-CrashLogFiles $b)
    $present = @{}
    foreach ($path in $files) {
        $present[$path.ToLowerInvariant()] = $true
        $item = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if (-not $item) { continue }
        $len = [long]$item.Length
        $isDump = ([System.IO.Path]::GetFileName($path) -like '*.crash.log')
        if ($isDump) {
            if (-not $script:crashWatch.ContainsKey($path)) {
                $script:crashWatch[$path] = @{ Offset = $len }
                if (-not $script:crashBaseline) {
                    Add-LogT 'log.crashDump' @([System.IO.Path]::GetFileName($path))
                }
            } else {
                $script:crashWatch[$path].Offset = $len
            }
            continue
        }
        if (-not $script:crashWatch.ContainsKey($path)) {
            if ($script:crashBaseline) {
                $script:crashWatch[$path] = @{ Offset = $len }
                continue
            }
            $script:crashWatch[$path] = @{ Offset = 0 }
        }
        $st = $script:crashWatch[$path]
        if ($len -lt [long]$st.Offset) { $st.Offset = 0 }
        if ($len -eq [long]$st.Offset) { continue }
        $chunk = Read-CrashAppend $path ([long]$st.Offset)
        if (-not $chunk.Ok) { continue }
        $st.Offset = [long]$chunk.Offset
        if ($script:crashBaseline) { continue }
        foreach ($line in ($chunk.Text -split "`r?`n")) {
            if (-not (Test-CrashLine $line)) { continue }
            $msg = Format-CrashLine $line
            if (-not $msg) { continue }
            Add-LogT 'log.crashLine' @($msg)
        }
    }
    foreach ($k in @($script:crashWatch.Keys)) {
        if (-not $present.ContainsKey($k.ToLowerInvariant())) { $script:crashWatch.Remove($k) }
    }
    if ($script:crashBaseline) {
        $script:crashBaseline = $false
        Add-LogT 'log.crashMonitor' @($files.Count)
    }
}

function Set-Texts($el, $dict) {
    if ($el -is [System.Windows.DependencyObject]) {
        if ($el -is [System.Windows.FrameworkElement] -and $el.Tag -is [string]) {
            $k = [string]$el.Tag
            if ($dict.ContainsKey($k)) {
                if ($el -is [System.Windows.Controls.Button]) { $el.Content = $dict[$k] }
                elseif ($el -is [System.Windows.Controls.CheckBox]) { $el.Content = $dict[$k] }
                elseif ($el -is [System.Windows.Controls.RadioButton]) { $el.Content = $dict[$k] }
                elseif ($el -is [System.Windows.Controls.TextBlock]) { $el.Text = $dict[$k] }
            }
        }
        foreach ($c in [System.Windows.LogicalTreeHelper]::GetChildren($el)) { Set-Texts $c $dict }
    }
}
function Update-LangButtons {
    $on = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#33FF3D8B')
    $off = [System.Windows.Media.Brushes]::Transparent
    $ui.BtnLangIt.Background = if ($script:lang -eq 'it') { $on } else { $off }
    $ui.BtnLangEn.Background = if ($script:lang -eq 'en') { $on } else { $off }
    $ui.BtnLangIt.Foreground = if ($script:lang -eq 'it') { [System.Windows.Media.Brushes]::White } else { [System.Windows.Media.Brushes]::Gray }
    $ui.BtnLangEn.Foreground = if ($script:lang -eq 'en') { [System.Windows.Media.Brushes]::White } else { [System.Windows.Media.Brushes]::Gray }
}
function Apply-Language([string]$lang) {
    if (-not $script:i18n.ContainsKey($lang)) { $lang = 'it' }
    $script:lang = $lang
    $dict = $script:i18n[$lang]
    Set-Texts $win $dict
    $win.Title = $dict['app.title']
    if ($ui.DragHandle) { $ui.DragHandle.ToolTip = $dict['header.drag'] }
    $script:suppressComboEvents = $true
    try {
        foreach ($cmb in @($ui.CmbChannel, $ui.CmbChannelCustom)) {
            if ($cmb) {
                $idx = $cmb.SelectedIndex
                $cmb.Items.Clear()
                [void]$cmb.Items.Add($dict['build.channelStable'])
                [void]$cmb.Items.Add($dict['build.channelPre'])
                if ($idx -lt 0 -or $idx -gt 1) { $idx = 0 }
                $cmb.SelectedIndex = $idx
            }
        }
        if ($ui.CmbConsole) {
            $ci = $ui.CmbConsole.SelectedIndex
            $ui.CmbConsole.Items.Clear()
            [void]$ui.CmbConsole.Items.Add($dict['build.consoleS'])
            [void]$ui.CmbConsole.Items.Add($dict['build.consoleX'])
            if ($ci -lt 0 -or $ci -gt 1) { $ci = 0 }
            $ui.CmbConsole.SelectedIndex = $ci
        }
        if ($ui.CmbGpu) {
            $gi = $ui.CmbGpu.SelectedIndex
            $ui.CmbGpu.Items.Clear()
            [void]$ui.CmbGpu.Items.Add('AMD')
            [void]$ui.CmbGpu.Items.Add('NVIDIA')
            if ($gi -lt 0 -or $gi -gt 1) { $gi = 0 }
            $ui.CmbGpu.SelectedIndex = $gi
        }
        if ($ui.CmbLogFilter) {
            $li = $ui.CmbLogFilter.SelectedIndex
            $ui.CmbLogFilter.Items.Clear()
            [void]$ui.CmbLogFilter.Items.Add($dict['log.all'])
            [void]$ui.CmbLogFilter.Items.Add($dict['log.errors'])
            [void]$ui.CmbLogFilter.Items.Add($dict['log.warnings'])
            if ($li -lt 0 -or $li -gt 2) { $li = 0 }
            $ui.CmbLogFilter.SelectedIndex = $li
        }
        if ($ui.CmbTelemetryPos) {
            $pi = $ui.CmbTelemetryPos.SelectedIndex
            $ui.CmbTelemetryPos.Items.Clear()
            foreach ($k in @('telemetry.topCenter', 'telemetry.topLeft', 'telemetry.topRight', 'telemetry.bottomCenter', 'telemetry.bottomLeft', 'telemetry.bottomRight')) { [void]$ui.CmbTelemetryPos.Items.Add($dict[$k]) }
            if ($pi -lt 0 -or $pi -gt 5) { $pi = 0 }
            $ui.CmbTelemetryPos.SelectedIndex = $pi
        }
        if ($ui.CmbTelemetryScale) {
            $si = $ui.CmbTelemetryScale.SelectedIndex
            $ui.CmbTelemetryScale.Items.Clear()
            foreach ($s in @('80%', '100%', '125%', '150%')) { [void]$ui.CmbTelemetryScale.Items.Add($s) }
            if ($si -lt 0 -or $si -gt 3) { $si = 1 }
            $ui.CmbTelemetryScale.SelectedIndex = $si
        }
        if ($ui.CmbSpeedUnit) {
            $sui = $ui.CmbSpeedUnit.SelectedIndex
            $ui.CmbSpeedUnit.Items.Clear()
            [void]$ui.CmbSpeedUnit.Items.Add('km/h')
            [void]$ui.CmbSpeedUnit.Items.Add('mph')
            if ($sui -lt 0 -or $sui -gt 1) { $sui = 0 }
            $ui.CmbSpeedUnit.SelectedIndex = $sui
        }
        if ($ui.CmbModsCategory) { Fill-ModsCategoryCombo }
    } finally {
        $script:suppressComboEvents = $false
    }
    $script:cfg.language = $lang
    $script:versionComboBuild = ''
    $script:versionComboCustom = ''
    Save-Config
    try { Write-TelemetryLayout } catch { }
    Update-LangButtons
    Update-Status
    try { Refresh-LogView } catch { }
    try { Refresh-SaveSummary } catch { }
    try { if ($ui.PageOptimize -and $ui.PageOptimize.Visibility -eq 'Visible') { Refresh-OptimizePage } } catch { }
    try { if ($ui.PageServers -and $ui.PageServers.Visibility -eq 'Visible') { Refresh-ServersPage } } catch { }
    try { if ($ui.PageMods -and $ui.PageMods.Visibility -eq 'Visible') { Refresh-ModsPage } } catch { }
    try { Update-ModMenuState } catch { }
    try { Update-DefaultBuildList } catch { }
    try { Refresh-LaunchOptions } catch { }
    if ($ui.TxtSearch) { $ui.TxtSearch.ToolTip = $dict['search.tooltip'] }
    if ($ui.BtnSettings) { $ui.BtnSettings.ToolTip = $dict['settings.title'] }
    try { if ($ui.TxtSearch -and ([string]$ui.TxtSearch.Text).Trim()) { Update-SearchResults } } catch { }
}

function Get-Build { return $script:cfg.builds.$($script:buildId) }
function Get-RepoPath($b) { return (Join-Path $root $b.repo) }
function Get-ManifestPath($b) {
    if (-not $b.manifest) { return '' }
    return (Join-Path (Get-RepoPath $b) $b.manifest)
}
function Get-ExePath($b) { return (Join-Path (Get-RepoPath $b) $b.exe) }
function Get-HomePath($b) { if ($b.home) { return (Join-Path $root $b.home) } return '' }
function Get-RuntimePath($b) { if ($b.runtime) { return (Join-Path $root $b.runtime) } return '' }
function Get-BuildInfoPath($b) { if ($b.buildInfo) { return (Join-Path $root $b.buildInfo) } return '' }

function Get-BuildVersion($b) {
    if ($b.cargoPackage) {
        $pkg = Join-Path (Get-RepoPath $b) $b.cargoPackage
        if (Test-Path -LiteralPath $pkg) {
            $m = Select-String -LiteralPath $pkg -Pattern '^\s*version\s*=\s*"([^"]+)"' | Select-Object -First 1
            if ($m) { return $m.Matches[0].Groups[1].Value }
        }
    }
    $bi = Get-BuildInfoPath $b
    if ($bi -and (Test-Path -LiteralPath $bi)) {
        $l = Get-Content -LiteralPath $bi -ErrorAction SilentlyContinue | Where-Object { $_ -like 'version=*' } | Select-Object -First 1
        if ($l) { return $l.Substring(8).Trim() }
    }
    if ($git) { try { $t = & $git -C (Get-RepoPath $b) describe --tags --abbrev=0 2>$null; if ($t) { return $t.Trim().TrimStart('v','V') } } catch { } }
    if ($b.precompiled) { return 'precompiled' }
    return 'dev'
}
function Get-BuildCommit($b) {
    $bi = Get-BuildInfoPath $b
    if ($bi -and (Test-Path -LiteralPath $bi)) {
        $l = Get-Content -LiteralPath $bi -ErrorAction SilentlyContinue | Where-Object { $_ -like 'commit=*' } | Select-Object -First 1
        if ($l) { return $l.Substring(7).Trim().Substring(0, [Math]::Min(9, $l.Substring(7).Trim().Length)) }
    }
    if ($git) { try { $c = & $git -C (Get-RepoPath $b) rev-parse --short HEAD 2>$null; if ($c) { return $c.Trim() } } catch { } }
    return '-'
}
function Get-BuildInfoTag($b) {
    $bi = Get-BuildInfoPath $b
    if ($bi -and (Test-Path -LiteralPath $bi)) {
        $l = Get-Content -LiteralPath $bi -ErrorAction SilentlyContinue | Where-Object { $_ -like 'tag=*' } | Select-Object -First 1
        if ($l) { return $l.Substring(4).Trim() }
    }
    return (Get-BuildVersion $b)
}
function Get-BuildState($b) {
    $exe = Get-ExePath $b
    if (-not (Test-Path -LiteralPath $exe)) { return @{ Need = $true; Why = (T 'status.exeMissing') } }
    if ($b.precompiled) { return @{ Need = $false; Why = (T 'status.precompiled') } }
    $head = ''
    if ($git) { try { $head = "$(& $git -C (Get-RepoPath $b) rev-parse HEAD 2>$null)".Trim() } catch { } }
    $bi = Get-BuildInfoPath $b
    $bc = ''
    if ($bi -and (Test-Path -LiteralPath $bi)) {
        $l = Get-Content -LiteralPath $bi -ErrorAction SilentlyContinue | Where-Object { $_ -like 'commit=*' } | Select-Object -First 1
        if ($l) { $bc = $l.Substring(7).Trim() }
    }
    if ($bc -and $head) {
        $n = [Math]::Min(9, [Math]::Min($bc.Length, $head.Length))
        $bcShort = $bc.Substring(0, $n).ToLowerInvariant()
        $headShort = $head.Substring(0, $n).ToLowerInvariant()
        if ($bcShort -ne $headShort) { return @{ Need = $true; Why = ((T 'status.exeFromSource') -f $bcShort, $headShort) } }
    }
    return @{ Need = $false; Why = (T 'status.aligned') }
}
# ----- Launch options (per build) -----
function Get-LarpOptionsPath($b) {
    $rt = Get-RuntimePath $b
    if (-not $rt) { $rt = Get-HomePath $b }
    if (-not $rt) { return '' }
    return (Join-Path $rt 'options.ini')
}

function Read-IniMap([string]$path) {
    $map = @{}
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $map }
    foreach ($line in Get-Content -LiteralPath $path -ErrorAction SilentlyContinue) {
        $t = ($line -replace '[;#].*$', '').Trim()
        if (-not $t -or $t -notmatch '=') { continue }
        $k, $v = $t -split '=', 2
        $map[$k.Trim().ToLowerInvariant()] = $v.Trim()
    }
    return $map
}

function Get-StreamBudgetDef($b) {
    if (-not $b) { return $null }
    $isLarpFamily = ([string]$b.launchMode -eq 'cmd') -or ($b.installer -in @('larpamd', 'larpcity'))
    $mode = ''
    $envVar = ''
    if ($isLarpFamily) {
        $mode = 'ini'
    } elseif ([string]$b.launchMode -in @('vodka', 'minixs') -or [string]$b.installer -in @('vodka', 'minixs')) {
        $mode = 'arg'
    } elseif ([string]$b.launchMode -ne 'script') {
        $isDarner = ([string]$b.engine -eq 'darner' -or [string]$b.process -eq 'darner' -or [string]$b.exe -match '(?i)darner')
        if ($isDarner) {
            $mode = 'env'; $envVar = 'DARNER_STREAM_BUDGET_MB'
        } else {
            $exe = Get-ExePath $b
            if ($exe -and (Test-Path -LiteralPath $exe)) {
                try {
                    $text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($exe))
                    if ($text.IndexOf('--stream-budget', [StringComparison]::Ordinal) -ge 0) { $mode = 'arg' }
                    elseif ($text.IndexOf('DARNER_STREAM_BUDGET_MB', [StringComparison]::Ordinal) -ge 0) { $mode = 'env'; $envVar = 'DARNER_STREAM_BUDGET_MB' }
                    elseif ($text.IndexOf('VICTORY_STREAM_BUDGET', [StringComparison]::Ordinal) -ge 0) { $mode = 'env'; $envVar = 'VICTORY_STREAM_BUDGET_MB' }
                } catch { }
            } else {
                $looksLarp = ([string]$b.engine -eq 'larp' -or [string]$b.process -eq 'larp' -or [string]$b.exe -match '(?i)larp')
                $looksVictory = ([string]$b.installer -eq 'bogdy' -or [string]$b.engine -eq 'victory' -or [string]$b.process -like 'victory*' -or [string]$b.exe -match '(?i)victory')
                if ($looksLarp -or $looksVictory -or [string]$b.launchArgs -match '^\s*run\b') { $mode = 'arg' }
            }
        }
    }
    if (-not $mode) {
        return @{ id='stream_budget'; label=(T 'opt.streamBudget'); kind='text'; default=''; defaultEnabled=$false; target='none'; supported=$false; descKey='opt.desc.streamBudgetUnsupported' }
    }
    $d = @{ id='stream_budget'; label=(T 'opt.streamBudget'); kind='text'; default=''; defaultEnabled=$false; target=$mode; supported=$true; descKey='opt.desc.streamBudget' }
    if ($mode -eq 'arg') { $d.arg = '--stream-budget' }
    if ($mode -eq 'env') { $d.env = if ($envVar) { $envVar } else { 'DARNER_STREAM_BUDGET_MB' } }
    return $d
}

function Get-LaunchOptionDefs($b) {
    if (-not $b) { return @() }
    $it = ($script:lang -ne 'en')
    $isLarpFamily = ([string]$b.launchMode -eq 'cmd') -or ($b.installer -in @('larpamd', 'larpcity'))
    $defs = @()
    if ($isLarpFamily) {
        $defs = @(
            @{ id='frame_rate'; label=(T 'opt.frameRate'); kind='choice'; choices=@('default', '30', '40', '60'); default='default'; defaultEnabled=$false; target='ini'; descKey='opt.desc.frameRate' },
            @{ id='wave_lanes'; label='Wave lanes'; kind='choice'; choices=@('default', '32', '64'); default='default'; defaultEnabled=$false; target='ini'; descKey='opt.desc.waveLanes' },
            @{ id='fsr_fg_version'; label='FSR FG version'; kind='choice'; choices=@('default', '3.1', '4.0'); default='default'; defaultEnabled=$false; target='ini'; descKey='opt.desc.fsrFgVersion' },
            @{ id='fg_proxy'; label='FG proxy'; kind='choice'; choices=@('off', 'on'); default='on'; defaultEnabled=$false; target='ini' },
            @{ id='gpu_debug'; label='GPU debug'; kind='choice'; choices=@('off', 'on'); default='on'; defaultEnabled=$false; target='ini' },
            @{ id='pipeline_wait'; label='Pipeline wait'; kind='text'; default='full'; defaultEnabled=$false; target='ini' },
            @{ id='cpu_cores'; label='CPU cores'; kind='choice'; choices=@('fast', 'free', 'title'); default='fast'; defaultEnabled=$false; target='ini' },
            @{ id='compile_threads'; label='Compile threads'; kind='text'; default='max'; defaultEnabled=$false; target='ini' },
            @{ id='antilag2'; label='AntiLag2'; kind='choice'; choices=@('menu', 'off', 'on'); default='menu'; defaultEnabled=$false; target='ini'; descKey='opt.desc.antiLag' },
            @{ id='xess_fg'; label='XeSS FG'; kind='choice'; choices=@('off', '2', '3', '4'); default='off'; defaultEnabled=$false; target='ini' },
            @{ id='game_taa'; label='Game TAA'; kind='choice'; choices=@('auto', 'keep'); default='auto'; defaultEnabled=$false; target='ini' },
            @{ id='prompts'; label='Prompts'; kind='choice'; choices=@('auto', 'keys', 'playstation', 'xbox'); default='auto'; defaultEnabled=$false; target='ini' },
            @{ id='intro'; label=$(if ($it) { 'Video introduttivo' } else { 'Intro video' }); kind='switch'; default='off'; defaultEnabled=$false; target='arg'; arg='-Intro'; descKey='opt.desc.intro' },
            @{ id='borderless'; label='Borderless'; kind='switch'; default='on'; defaultEnabled=$true; target='env'; env='LARP_BORDERLESS'; on='1'; off='0'; descKey='opt.desc.borderless' }
        )
    } elseif ($b.installer -in @('minixs', 'vodka')) {
        $isVodka = ([string]$b.installer -eq 'vodka')
        $vendor = [string]$b.gpuVendor
        if (-not $vendor) { $vendor = Get-DetectedGpuVendor }
        $defUpscaler = if ($vendor -eq 'amd') { 'fsr' } elseif ($vendor -eq 'nvidia') { 'dlss' } else { 'fsr' }
        $upscalers = if ($isVodka) { @('off', 'dlss', 'fsr', 'xess') } else { @('off', 'dlss', 'fsr', 'dittosr') }
        $generators = if ($isVodka) { @('dlss', 'fsr', 'xess') } else { @('dlss', 'fsr', 'mvfg', 'ditto') }
        $defGenerator = if ($vendor -eq 'amd') { 'fsr' } else { 'dlss' }
        $defs = @(
            @{ id='display_mode'; label=(T 'opt.windowMode'); kind='choice'; choices=@('borderless', 'windowed'); default='borderless'; defaultEnabled=$false; target='env'; env='LARP_DISPLAY_MODE'; descKey='opt.desc.displayMode' },
            @{ id='resolution'; label=(T 'opt.resolution'); kind='text'; default=''; defaultEnabled=$false; target='env'; env='LARP_RESOLUTION'; descKey='opt.desc.resolution' },
            @{ id='frame_rate'; label=(T 'opt.frameRate'); kind='choice'; choices=@('30', '40', '60'); default='60'; defaultEnabled=$false; target='env'; env='LARP_FRAME_RATE'; descKey='opt.desc.frameRate' },
            @{ id='upscaler'; label=(T 'opt.upscaler'); kind='choice'; choices=$upscalers; default=$defUpscaler; defaultEnabled=$false; target='env'; env='LARP_UPSCALER'; descKey='opt.desc.upscaler' },
            @{ id='upscaler_scale'; label=(T 'opt.upscalerMode'); kind='choice'; choices=@('1', '0.77', '0.67', '0.58', '0.5', '0.33'); default='0.67'; defaultEnabled=$false; target='env'; env='LARP_UPSCALER_SCALE'; descKey='opt.desc.upscalerMode' },
            @{ id='frame_generation'; label=(T 'opt.frameGeneration'); kind='choice'; choices=@('off', '2x', '3x', '4x'); default='2x'; defaultEnabled=$false; target='env'; env='LARP_FRAME_GENERATION'; descKey='opt.desc.frameGeneration' },
            @{ id='frame_generator'; label=(T 'opt.frameGenerator'); kind='choice'; choices=$generators; default=$defGenerator; defaultEnabled=$false; target='env'; env='LARP_FRAME_GENERATOR'; descKey='opt.desc.frameGenerator' },
            @{ id='reflex'; label=(T 'opt.reflex'); kind='choice'; choices=@('off', 'on', 'boost'); default='on'; defaultEnabled=$false; target='env'; env='LARP_REFLEX'; descKey='opt.desc.reflex' },
            @{ id='anti_lag'; label=(T 'opt.antiLag'); kind='choice'; choices=@('off', 'on'); default='on'; defaultEnabled=$false; target='env'; env='LARP_ANTI_LAG'; descKey='opt.desc.antiLag' },
            @{ id='hdr'; label=(T 'opt.hdr'); kind='choice'; choices=@('off', 'on'); default='on'; defaultEnabled=$false; target='env'; env='LARP_HDR'; descKey='opt.desc.hdr' },
            @{ id='pipeline_workers'; label=(T 'opt.pipelineWorkers'); kind='text'; default=''; defaultEnabled=$false; target='env'; env='LARP_PIPELINE_WORKERS'; descKey='opt.desc.pipelineWorkers' }
        )
    } elseif ([string]$b.installer -eq 'bogdy') {
        $defs = @(
            @{ id='borderless'; label='Borderless'; kind='switch'; default='on'; defaultEnabled=$true; target='env'; env='VICTORY_BORDERLESS'; on='1'; off='0' },
            @{ id='frameGen'; label='Frame generation'; kind='switch'; default='on'; defaultEnabled=$true; target='env'; env='VICTORY_FSR_FRAMEGEN'; on='1'; off='0' },
            @{ id='rayTracing'; label=$(if ($it) { 'Ray tracing' } else { 'Ray tracing' }); kind='switch'; default='off'; defaultEnabled=$false; target='env'; env='VICTORY_RAY_TRACING'; on='1'; off='0' },
            @{ id='fsrVersion'; label='FSR version'; kind='choice'; choices=@('3', '4'); default='4'; defaultEnabled=$false; target='env'; env='VICTORY_FSR_VERSION' }
        )
    } elseif ([string]$b.process -eq 'victory' -and [string]$b.launchMode -eq 'script') {
        $defs = @(
            @{ id='borderless'; label='Borderless'; kind='switch'; default='on'; defaultEnabled=$true; target='avvia'; arg='-Borderless' },
            @{ id='dualsense'; label='DualSense'; kind='switch'; default='on'; defaultEnabled=$true; target='avvia'; arg='-DualSense' },
            @{ id='log'; label='Log'; kind='switch'; default='on'; defaultEnabled=$true; target='avvia'; arg='-Log' },
            @{ id='frameGen'; label='Frame generation'; kind='switch'; default='off'; defaultEnabled=$false; target='avvia'; arg='-FrameGen' },
            @{ id='rayTracing'; label=$(if ($it) { 'Ray tracing' } else { 'Ray tracing' }); kind='switch'; default='off'; defaultEnabled=$false; target='avvia'; arg='-RayTracing' },
            @{ id='skipIntro'; label=$(if ($it) { 'Salta intro' } else { 'Skip intro' }); kind='switch'; default='off'; defaultEnabled=$false; target='avvia'; arg='-SkipIntro' },
            @{ id='fsrProfile'; label='FSR profile'; kind='choice'; choices=@('quality', 'balanced', 'performance'); default='quality'; defaultEnabled=$true; target='avvia'; arg='-Fsr3' },
            @{ id='fsrVersion'; label='FSR version'; kind='choice'; choices=@('3', '4'); default='4'; defaultEnabled=$false; target='avvia'; arg='-FsrVersion' }
        )
    }
    $sb = Get-StreamBudgetDef $b
    if ($sb) { $defs = @($defs) + @($sb) }
    return $defs
}

function Get-LaunchOptionCliArgs($b) {
    $out = @()
    foreach ($def in @(Get-LaunchOptionDefs $b)) {
        if ([string]$def.target -ne 'arg' -or [string]$def.id -eq 'intro') { continue }
        if ($def.ContainsKey('supported') -and -not $def.supported) { continue }
        if (-not $def.arg) { continue }
        $st = Get-LaunchOptionState $b $def
        if ($st.Enabled -and [string]$st.Value) {
            $out += [string]$def.arg
            $out += [string]$st.Value
        }
    }
    return $out
}

function Get-LaunchOptionState($b, $def, $iniMap = $null) {
    $lo = $b.launchOptions
    if ($lo) {
        $p = $lo.PSObject.Properties[$def.id]
        if ($p -and $p.Value) {
            return @{ Enabled = [bool]$p.Value.enabled; Value = [string]$p.Value.value }
        }
    }
    if ([string]$def.target -eq 'ini') {
        if ($null -eq $iniMap) { $iniMap = Read-IniMap (Get-LarpOptionsPath $b) }
        if ($iniMap.ContainsKey([string]$def.id)) {
            return @{ Enabled = $true; Value = [string]$iniMap[[string]$def.id] }
        }
    }
    return @{ Enabled = [bool]$def.defaultEnabled; Value = [string]$def.default }
}

function Set-LaunchOptionState($b, $def, [bool]$enabled, [string]$value) {
    if (-not $b.launchOptions) {
        $b | Add-Member -NotePropertyName launchOptions -NotePropertyValue ([pscustomobject]@{}) -Force
    }
    if (-not $value) { $value = [string]$def.default }
    $obj = [pscustomobject]@{ enabled = $enabled; value = $value }
    $b.launchOptions | Add-Member -NotePropertyName ([string]$def.id) -NotePropertyValue $obj -Force
}

function Apply-LarpLaunchOptions($b) {
    $defs = @(Get-LaunchOptionDefs $b | Where-Object { [string]$_.target -eq 'ini' })
    if ($defs.Count -eq 0) { return }
    $path = Get-LarpOptionsPath $b
    if (-not $path) { return }
    $exists = Test-Path -LiteralPath $path
    $lines = New-Object System.Collections.Generic.List[string]
    if ($exists) {
        foreach ($l in @(Get-Content -LiteralPath $path -ErrorAction SilentlyContinue)) { [void]$lines.Add($l) }
    }
    $iniMap = if ($exists) { Read-IniMap $path } else { @{} }
    foreach ($def in $defs) {
        $st = Get-LaunchOptionState $b $def $iniMap
        $key = [regex]::Escape([string]$def.id)
        $idx = -1
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match ('^\s*' + $key + '\s*=')) { $idx = $i; break }
        }
        if ($st.Enabled) {
            $newLine = "$($def.id) = $($st.Value)"
            if ($idx -ge 0) { $lines[$idx] = $newLine } else { [void]$lines.Add($newLine) }
        } elseif ($idx -ge 0) {
            $lines.RemoveAt($idx)
        }
    }
    if (-not $exists -and $lines.Count -eq 0) { return }
    $parent = Split-Path -Parent $path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    Set-Content -LiteralPath $path -Value $lines -Encoding ASCII
}

function Get-LaunchEnvMap($b) {
    $map = @{}
    foreach ($def in @(Get-LaunchOptionDefs $b)) {
        if ([string]$def.target -ne 'env') { continue }
        $st = Get-LaunchOptionState $b $def
        if ($st.Enabled) {
            $val = if ([string]$def.kind -eq 'switch') { [string]$def.on } else { [string]$st.Value }
            $map[[string]$def.env] = if ($val -eq '') { $null } else { $val }
        } else {
            $map[[string]$def.env] = if ($def.off) { [string]$def.off } else { $null }
        }
    }
    return $map
}

function Import-BuildUserEnv($b) {
    $applied = @()
    if (-not $b) { return $applied }
    $repo = Get-RepoPath $b
    if (-not $repo) { return $applied }
    $path = Join-Path $repo 'user.env'
    if (-not (Test-Path -LiteralPath $path)) { return $applied }
    foreach ($raw in @(Get-Content -LiteralPath $path -ErrorAction SilentlyContinue)) {
        $line = ([string]$raw).Trim()
        if (-not $line -or $line.StartsWith('#') -or $line.StartsWith(';')) { continue }
        $line = $line -replace '^(?i)set\s+', ''
        if ($line -match '^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$') {
            $key = $Matches[1]
            $val = $Matches[2].Trim()
            if ($val.Length -ge 2 -and (($val.StartsWith('"') -and $val.EndsWith('"')) -or ($val.StartsWith("'") -and $val.EndsWith("'")))) {
                $val = $val.Substring(1, $val.Length - 2)
            }
            Set-Item -Path ('Env:' + $key) -Value $val
            if ($applied -notcontains $key) { $applied += $key }
        }
    }
    return $applied
}

function Get-ExtraLaunchArgs($b) {
    if (-not $b -or -not $b.launchOptions) { return '' }
    $p = $b.launchOptions.PSObject.Properties['extraArgs']
    if ($p -and $p.Value) { return [string]$p.Value.value }
    return ''
}

function Set-LarpCityDisplayPatch($b) {
    if (-not $b) { return }
    $rt = Get-RuntimePath $b
    if (-not $rt) { return }
    $lp = Join-Path $rt 'bin\launch.ps1'
    if (-not (Test-Path -LiteralPath $lp)) { return }
    $text = [IO.File]::ReadAllText($lp, [Text.Encoding]::UTF8)
    if ($text -match 'SPECTRE_DISPLAY_PATCH') { return }
    $lines = [IO.File]::ReadAllLines($lp, [Text.Encoding]::UTF8)
    $out = New-Object System.Collections.Generic.List[string]
    $added = $false
    foreach ($line in $lines) {
        if (-not $added -and $line -match '^\s*\$args_\s*=\s*@\(''run''') {
            [void]$out.Add('# SPECTRE_DISPLAY_PATCH')
            [void]$out.Add('if ($env:SPECTRE_DISPLAY_MODE) { $env:LARP_DISPLAY_MODE = $env:SPECTRE_DISPLAY_MODE }')
            [void]$out.Add("if (`$env:SPECTRE_BORDERLESS -eq '1') { `$env:LARP_BORDERLESS = '1' }")
            $added = $true
        }
        [void]$out.Add($line)
        if (-not $added -and $line -match 'Get-ChildItem env:LARP_\*') {
            [void]$out.Add('# SPECTRE_DISPLAY_PATCH')
            [void]$out.Add('if ($env:SPECTRE_DISPLAY_MODE) { $env:LARP_DISPLAY_MODE = $env:SPECTRE_DISPLAY_MODE }')
            [void]$out.Add("if (`$env:SPECTRE_BORDERLESS -eq '1') { `$env:LARP_BORDERLESS = '1' }")
            $added = $true
        }
    }
    if ($added) { [IO.File]::WriteAllLines($lp, $out, (New-Object System.Text.UTF8Encoding($true))) }
}

function Refresh-LaunchOptions {
    if (-not $ui.PnlLaunchOptions) { return }
    $b = Get-Build
    $ui.PnlLaunchOptions.Children.Clear()
    $script:launchRows = @()
    $iniMap = Read-IniMap (Get-LarpOptionsPath $b)
    $defs = @(Get-LaunchOptionDefs $b)
    if ($defs.Count -eq 0) {
        $t = New-Object System.Windows.Controls.TextBlock
        $t.Text = T 'launchOptions.none'
        $t.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
        $t.FontSize = 11.5
        $t.TextWrapping = 'Wrap'
        [void]$ui.PnlLaunchOptions.Children.Add($t)
    }
    $isLarpFamily = ([string]$b.launchMode -eq 'cmd') -or ($b.installer -in @('larpamd', 'larpcity'))
    $presetOk = $isLarpFamily -or ([string]$b.installer -eq 'bogdy') -or ([string]$b.process -eq 'victory' -and [string]$b.launchMode -eq 'script')
    if ($ui.PnlLaunchPresets) { $ui.PnlLaunchPresets.Visibility = if ($presetOk) { 'Visible' } else { 'Collapsed' } }
    foreach ($btn in @($ui.BtnPresetStable, $ui.BtnPresetPerformance, $ui.BtnPresetQuality)) {
        if ($btn) { $btn.IsEnabled = $presetOk }
    }
    $lastGroup = ''
    foreach ($d in $defs) {
        $d.group = switch ([string]$d.id) {
            { $_ -in @('frame_rate', 'stream_budget', 'wave_lanes', 'fsr_fg_version', 'fg_proxy', 'gpu_debug', 'game_taa', 'prompts', 'fsrProfile', 'fsrVersion', 'borderless', 'display_mode', 'resolution', 'upscaler', 'upscaler_scale', 'frame_generation', 'frame_generator', 'hdr') } { 'opt.group.video' }
            { $_ -in @('pipeline_wait', 'cpu_cores', 'compile_threads', 'antilag2', 'xess_fg', 'frameGen', 'rayTracing', 'reflex', 'pipeline_workers') } { 'opt.group.performance' }
            default { 'opt.group.launch' }
        }
    }
    $defs = @($defs | Sort-Object { switch ([string]$_.group) { 'opt.group.video' { 0 } 'opt.group.performance' { 1 } default { 2 } } })
    foreach ($def in $defs) {
        $groupKey = [string]$def.group
        $groupLabel = T $groupKey
        if ($groupLabel -and $groupLabel -ne $lastGroup) {
            $h = New-Object System.Windows.Controls.TextBlock
            $h.Text = $groupLabel
            $h.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFB15C')
            $h.FontFamily = 'Segoe UI'
            $h.FontSize = 11
            $h.FontWeight = 'Bold'
            $h.Margin = '0,8,0,4'
            [void]$ui.PnlLaunchOptions.Children.Add($h)
            $lastGroup = $groupLabel
        }
        $st = Get-LaunchOptionState $b $def $iniMap
        $supported = -not ($def.ContainsKey('supported') -and -not $def.supported)
        $row = New-Object System.Windows.Controls.Border
        $row.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#99110E1F')
        $row.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#22FFFFFF')
        $row.BorderThickness = '1'
        $row.CornerRadius = '8'
        $row.Padding = '12,8'
        $row.Margin = '0,0,0,6'
        if (-not $supported) { $row.Opacity = 0.6 }
        $rowStack = New-Object System.Windows.Controls.StackPanel
        $grid = New-Object System.Windows.Controls.Grid
        $c1 = New-Object System.Windows.Controls.ColumnDefinition
        $c2 = New-Object System.Windows.Controls.ColumnDefinition
        $c2.Width = [System.Windows.GridLength]::Auto
        $grid.ColumnDefinitions.Add($c1)
        $grid.ColumnDefinitions.Add($c2)
        $chk = New-Object System.Windows.Controls.CheckBox
        $chk.Style = $win.FindResource('Toggle')
        $chk.Content = [string]$def.label
        $chk.IsChecked = ($supported -and [bool]$st.Enabled)
        $chk.IsEnabled = $supported
        $chk.HorizontalAlignment = 'Left'
        $chk.VerticalAlignment = 'Center'
        [System.Windows.Controls.Grid]::SetColumn($chk, 0)
        [void]$grid.Children.Add($chk)
        $inp = $null
        if ([string]$def.kind -eq 'choice') {
            $inp = New-Object System.Windows.Controls.ComboBox
            $inp.Style = $win.FindResource('Combo')
            $inp.Width = 180
            foreach ($c in @($def.choices)) { [void]$inp.Items.Add($c) }
            if ($inp.Items.Contains([string]$st.Value)) { $inp.SelectedItem = [string]$st.Value } elseif ($inp.Items.Count -gt 0) { $inp.SelectedIndex = 0 }
            $inp.IsEnabled = ($supported -and [bool]$st.Enabled)
            $inp.VerticalAlignment = 'Center'
            [System.Windows.Controls.Grid]::SetColumn($inp, 1)
            [void]$grid.Children.Add($inp)
        } elseif ([string]$def.kind -eq 'text') {
            $inp = New-Object System.Windows.Controls.TextBox
            $inp.Style = $win.FindResource('Input')
            $inp.Width = 180
            if ([string]$def.id -eq 'stream_budget') { $inp.ToolTip = T 'opt.desc.streamBudget' }
            $inp.Text = [string]$st.Value
            $inp.IsEnabled = ($supported -and [bool]$st.Enabled)
            $inp.VerticalAlignment = 'Center'
            [System.Windows.Controls.Grid]::SetColumn($inp, 1)
            [void]$grid.Children.Add($inp)
        }
        if ($inp) {
            $handler = { $inp.IsEnabled = [bool]$chk.IsChecked }.GetNewClosure()
            $chk.Add_Click($handler)
        }
        [void]$rowStack.Children.Add($grid)
        $desc = ''
        if ($def.ContainsKey('descKey') -and $def.descKey) { $desc = T ([string]$def.descKey) }
        if ($desc) {
            $dt = New-Object System.Windows.Controls.TextBlock
            $dt.Text = $desc
            $dt.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
            $dt.FontFamily = 'Segoe UI'
            $dt.FontSize = 10.5
            $dt.TextWrapping = 'Wrap'
            $dt.Margin = '52,3,0,0'
            [void]$rowStack.Children.Add($dt)
        }
        $row.Child = $rowStack
        [void]$ui.PnlLaunchOptions.Children.Add($row)
        $script:launchRows += @{ Def = $def; Check = $chk; Input = $inp }
    }
    if ($ui.TxtExtraArgs) { $ui.TxtExtraArgs.Text = Get-ExtraLaunchArgs $b }
    if ($ui.TxtLaunchOptionsStatus) { $ui.TxtLaunchOptionsStatus.Text = "$($b.name) - $(T 'launchOptions.desc')" }
}

function Save-LaunchOptions {
    $b = Get-Build
    if (-not $b) { return }
    if (-not $script:launchRows -or $script:launchRows.Count -eq 0) { Refresh-LaunchOptions }
    foreach ($row in @($script:launchRows)) {
        $def = $row.Def
        if ($def.ContainsKey('supported') -and -not $def.supported) { continue }
        $enabled = [bool]$row.Check.IsChecked
        $value = ''
        if ($row.Input) {
            if ($row.Input -is [System.Windows.Controls.ComboBox]) { $value = [string]$row.Input.SelectedItem }
            else { $value = ([string]$row.Input.Text).Trim() }
        }
        if ([string]$def.kind -eq 'switch') { $value = if ($enabled) { 'on' } else { 'off' } }
        if ([string]$def.id -eq 'stream_budget' -and $enabled -and $value -notmatch '^[1-9][0-9]{0,6}$') {
            Show-Notification (T 'app.title') (T 'launchOptions.streamBudgetInvalid') 'warning' 8
            return
        }
        Set-LaunchOptionState $b $def $enabled $value
    }
    $extra = ''
    if ($ui.TxtExtraArgs) { $extra = ([string]$ui.TxtExtraArgs.Text).Trim() }
    $b | Add-Member -NotePropertyName launchOptions -NotePropertyValue $(if ($b.launchOptions) { $b.launchOptions } else { [pscustomobject]@{} }) -Force
    $b.launchOptions | Add-Member -NotePropertyName extraArgs -NotePropertyValue ([pscustomobject]@{ enabled = [bool]$extra; value = $extra }) -Force
    Apply-LarpLaunchOptions $b
    Save-Config
    if ($ui.TxtLaunchOptionsStatus) { $ui.TxtLaunchOptionsStatus.Text = (T 'launchOptions.saved') -f $b.name }
    Add-LogT 'launchOptions.saved' @($b.name)
    Refresh-LaunchOptions
}

function Apply-LaunchPreset([string]$name) {
    $b = Get-Build
    $defs = @(Get-LaunchOptionDefs $b)
    if ($defs.Count -eq 0) { Show-Notification (T 'app.title') (T 'launchOptions.presetUnavailable') 'warning' 6; return }
    $set = {
        param($id, $enabled, $value)
        $def = $defs | Where-Object { [string]$_.id -eq $id } | Select-Object -First 1
        if ($def) { Set-LaunchOptionState $b $def $enabled $value }
    }
    $isLarpFamily = ([string]$b.launchMode -eq 'cmd') -or ($b.installer -in @('larpamd', 'larpcity'))
    if ($isLarpFamily) {
        & $set 'frame_rate' $true '60'
        & $set 'borderless' $true 'on'
        & $set 'intro' $false 'off'
        & $set 'gpu_debug' $true 'on'
        & $set 'fg_proxy' $true 'off'
        & $set 'xess_fg' $true 'off'
        & $set 'game_taa' $true 'auto'
        & $set 'prompts' $true 'auto'
        if ($name -eq 'performance') {
            & $set 'stream_budget' $true '2000'
            & $set 'pipeline_wait' $true '8'
            & $set 'cpu_cores' $true 'fast'
            & $set 'compile_threads' $true 'max'
            & $set 'antilag2' $true 'on'
            & $set 'fsr_fg_version' $true 'default'
        } elseif ($name -eq 'quality') {
            & $set 'stream_budget' $true 'default'
            & $set 'pipeline_wait' $true 'full'
            & $set 'cpu_cores' $true 'fast'
            & $set 'compile_threads' $true 'max'
            & $set 'antilag2' $true 'menu'
            & $set 'fsr_fg_version' $true '4.0'
        } else {
            & $set 'stream_budget' $true 'default'
            & $set 'pipeline_wait' $true 'full'
            & $set 'cpu_cores' $true 'fast'
            & $set 'compile_threads' $true 'max'
            & $set 'antilag2' $true 'menu'
            & $set 'fsr_fg_version' $true 'default'
        }
    } elseif ($b.installer -eq 'bogdy') {
        & $set 'borderless' $true 'on'
        & $set 'frameGen' $true 'on'
        if ($name -eq 'quality') { & $set 'rayTracing' $true 'on'; & $set 'fsrVersion' $true '4' }
        elseif ($name -eq 'performance') { & $set 'rayTracing' $false 'off'; & $set 'fsrVersion' $true '3' }
        else { & $set 'rayTracing' $false 'off'; & $set 'fsrVersion' $false '4' }
    } elseif ($b.process -eq 'victory' -and $b.launchMode -eq 'script') {
        & $set 'borderless' $true 'on'
        if ($name -eq 'performance') {
            & $set 'frameGen' $true 'on'; & $set 'rayTracing' $false 'off'; & $set 'skipIntro' $true 'on'
            & $set 'fsrProfile' $true 'performance'; & $set 'fsrVersion' $false '4'
            & $set 'log' $false 'off'; & $set 'dualsense' $false 'off'
        } elseif ($name -eq 'quality') {
            & $set 'frameGen' $false 'off'; & $set 'rayTracing' $true 'on'; & $set 'skipIntro' $false 'off'
            & $set 'fsrProfile' $true 'quality'; & $set 'fsrVersion' $true '4'
            & $set 'log' $true 'on'; & $set 'dualsense' $true 'on'
        } else {
            & $set 'frameGen' $false 'off'; & $set 'rayTracing' $false 'off'; & $set 'skipIntro' $false 'off'
            & $set 'fsrProfile' $true 'quality'; & $set 'fsrVersion' $false '4'
            & $set 'log' $true 'on'; & $set 'dualsense' $true 'on'
        }
    } else {
        Show-Notification (T 'app.title') (T 'launchOptions.presetUnavailable') 'warning' 6
        return
    }
    Apply-LarpLaunchOptions $b
    Save-Config
    Refresh-LaunchOptions
    $label = switch ($name) { 'performance' { T 'launchOptions.presetPerformance' } 'quality' { T 'launchOptions.presetQuality' } default { T 'launchOptions.presetStable' } }
    Add-LogT 'launchOptions.presetApplied' @($label)
    Show-Notification (T 'app.title') ((T 'launchOptions.presetApplied') -f $label) 'success' 5
}

function Reset-LaunchOptions {
    $b = Get-Build
    if (-not $b) { return }
    foreach ($def in @(Get-LaunchOptionDefs $b)) {
        Set-LaunchOptionState $b $def $false ([string]$def.default)
    }
    Apply-LarpLaunchOptions $b
    if ($b.PSObject.Properties['launchOptions']) { $b.PSObject.Properties.Remove('launchOptions') }
    Save-Config
    if ($ui.TxtLaunchOptionsStatus) { $ui.TxtLaunchOptionsStatus.Text = (T 'launchOptions.reset') }
    Add-LogT 'log.launchOptionsReset' @($b.name)
    Refresh-LaunchOptions
}

# ----- Build optimization (vendor-neutral VODKA-style flags + native mods) -----
function Get-OptimizeOptionDefs($b) {
    return @(
        @{ id='defer_lists'; env='LARP_DEFER_LISTS'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.defer'; desc='optimize.opt.deferDesc' },
        @{ id='thin_threads'; env='LARP_THIN_THREADS'; group='optimize.group.lists'; kind='choice'; choices=@('auto','2','4','6','8','12','16'); default='auto'; title='optimize.opt.thin_threads'; desc='optimize.opt.thin_threadsDesc' },
        @{ id='thin_largest'; env='LARP_THIN_LARGEST_FIRST'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.thin_largest'; desc='optimize.opt.thin_largestDesc' },
        @{ id='submit_ahead'; env='LARP_SUBMIT_AHEAD'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.submit_ahead'; desc='optimize.opt.submit_aheadDesc' },
        @{ id='send_as_prepared'; env='LARP_SEND_AS_PREPARED'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.send_as_prepared'; desc='optimize.opt.send_as_preparedDesc' },
        @{ id='coalesce_sends'; env='LARP_COALESCE_SENDS'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.coalesce_sends'; desc='optimize.opt.coalesce_sendsDesc' },
        @{ id='upload_shared'; env='LARP_UPLOAD_ARENA_SHARED'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.upload_shared'; desc='optimize.opt.upload_sharedDesc' },
        @{ id='upload_ahead'; env='LARP_UPLOAD_ARENA_AHEAD'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.upload_ahead'; desc='optimize.opt.upload_aheadDesc' },
        @{ id='upload_retain'; env='LARP_UPLOAD_HEAP_RETAIN'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.upload_retain'; desc='optimize.opt.upload_retainDesc' },
        @{ id='heap_grow_one'; env='LARP_HEAP_GROW_ONE'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.heap_grow_one'; desc='optimize.opt.heap_grow_oneDesc' },
        @{ id='async_resident'; env='LARP_ASYNC_RESIDENT'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.async_resident'; desc='optimize.opt.async_residentDesc' },
        @{ id='barrier_merge'; env='LARP_BARRIER_MERGE'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.barrier_merge'; desc='optimize.opt.barrier_mergeDesc' },
        @{ id='cull_first'; env='LARP_CULL_FIRST'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.cull_first'; desc='optimize.opt.cull_firstDesc' },
        @{ id='bg_ecores'; env='LARP_BG_ECORES'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.bg_ecores'; desc='optimize.opt.bg_ecoresDesc' },
        @{ id='priority_boost'; env='LARP_PRIORITY_BOOST'; group='optimize.group.lists'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.priority_boost'; desc='optimize.opt.priority_boostDesc' },
        @{ id='cores'; env='LARP_CORES'; group='optimize.group.cpu'; kind='choice'; choices=@('auto','fast','free','title','ccd'); default='auto'; title='optimize.opt.cores'; desc='optimize.opt.coresDesc' },
        @{ id='subrender'; env='LARP_SUBRENDER_WORKERS'; group='optimize.group.cpu'; kind='choice'; choices=@('auto','5','6','7','8'); default='auto'; title='optimize.opt.subrender'; desc='optimize.opt.subrenderDesc' },
        @{ id='dstorage'; env='LARP_DSTORAGE_WORKERS'; group='optimize.group.cpu'; kind='choice'; choices=@('auto','4','6','8','12','16','24'); default='auto'; title='optimize.opt.dstorage'; desc='optimize.opt.dstorageDesc' },
        @{ id='native_mods'; env='LARP_NO_MODS'; group='optimize.group.compat'; kind='tristate'; default='auto'; on='0'; off='1'; title='optimize.opt.native_mods'; desc='optimize.opt.native_modsDesc' },
        @{ id='weather_fix'; env='LARP_WEATHER_FIX'; group='optimize.group.compat'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.weather_fix'; desc='optimize.opt.weather_fixDesc' },
        @{ id='first_person'; env='LARP_FIRST_PERSON'; group='optimize.group.compat'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.first_person'; desc='optimize.opt.first_personDesc' },
        @{ id='one_queue'; env='LARP_ONE_QUEUE'; group='optimize.group.compat'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.one_queue'; desc='optimize.opt.one_queueDesc' },
        @{ id='ultrawide'; env='LARP_ULTRAWIDE'; group='optimize.group.compat'; kind='tristate'; default='auto'; on='1'; off='0'; title='optimize.opt.ultrawide'; desc='optimize.opt.ultrawideDesc' }
    )
}

function Get-LarpExeCapabilities($b) {
    if (-not $b) { return @{} }
    $exe = Get-ExePath $b
    if (-not $exe -or -not (Test-Path -LiteralPath $exe)) { return @{} }
    $item = $null
    try { $item = Get-Item -LiteralPath $exe -ErrorAction Stop } catch { }
    $stamp = if ($item) { '{0}|{1}|{2}' -f $exe, $item.LastWriteTimeUtc.Ticks, $item.Length } else { [string]$exe }
    if ($script:larpCapabilities -and $script:larpCapabilities.Stamp -eq $stamp) { return $script:larpCapabilities.Map }
    $map = @{}
    $names = @(
        'LARP_DEFER_LISTS','LARP_THIN_THREADS','LARP_THIN_LARGEST_FIRST','LARP_SUBMIT_AHEAD',
        'LARP_SEND_AS_PREPARED','LARP_COALESCE_SENDS','LARP_UPLOAD_ARENA_SHARED','LARP_UPLOAD_ARENA_AHEAD',
        'LARP_UPLOAD_HEAP_RETAIN','LARP_HEAP_GROW_ONE','LARP_ASYNC_RESIDENT','LARP_BARRIER_MERGE',
        'LARP_CULL_FIRST','LARP_BG_ECORES','LARP_PRIORITY_BOOST','LARP_CORES','LARP_SUBRENDER_WORKERS',
        'LARP_DSTORAGE_WORKERS','LARP_NO_MODS','LARP_WEATHER_FIX','LARP_FIRST_PERSON','LARP_ONE_QUEUE','LARP_ULTRAWIDE'
    )
    try {
        $text = [System.Text.Encoding]::ASCII.GetString([System.IO.File]::ReadAllBytes($exe))
        foreach ($name in $names) {
            if ($text.IndexOf([string]$name, [System.StringComparison]::Ordinal) -ge 0) { $map[[string]$name] = $true }
        }
    } catch { }
    $script:larpCapabilities = @{ Stamp = $stamp; Map = $map }
    return $map
}

function Test-LarpOptimizeSupport($b, $def) {
    if (-not $def) { return $false }
    $caps = Get-LarpExeCapabilities $b
    return [bool]$caps[[string]$def.env]
}

function Get-OptimizeValue($b, $def) {
    if ($b -and $b.launchOptions) {
        $p = $b.launchOptions.PSObject.Properties[[string]$def.id]
        if ($p -and $p.Value) {
            $v = [string]$p.Value.value
            if ($v) { return $v }
        }
    }
    return [string]$def.default
}

function Set-OptimizeValue($b, $def, [string]$value) {
    if (-not $b) { return }
    if (-not $b.launchOptions) {
        $b | Add-Member -NotePropertyName launchOptions -NotePropertyValue ([pscustomobject]@{}) -Force
    }
    $obj = [pscustomobject]@{ enabled = ($value -ne 'auto'); value = $value }
    $b.launchOptions | Add-Member -NotePropertyName ([string]$def.id) -NotePropertyValue $obj -Force
}

function Convert-OptimizeEnvValue($def, [string]$value) {
    if (-not $value -or $value -eq 'auto') { return $null }
    if ([string]$def.kind -eq 'tristate') {
        if ($value -eq 'on') { return [string]$def.on }
        if ($value -eq 'off') { return [string]$def.off }
        return $null
    }
    return [string]$value
}

function Get-OptimizeEnvMap($b) {
    $map = @{}
    foreach ($def in @(Get-OptimizeOptionDefs $b)) {
        if (-not (Test-LarpOptimizeSupport $b $def)) { continue }
        $v = Convert-OptimizeEnvValue $def (Get-OptimizeValue $b $def)
        if ($null -ne $v) { $map[[string]$def.env] = $v }
    }
    return $map
}

function Apply-OptimizeUserEnv($b) {
    if (-not $b) { return }
    $rt = Get-RuntimePath $b
    if (-not $rt) { return }
    if (-not (Test-Path -LiteralPath (Join-Path $rt 'bin\launch.ps1'))) { return }
    $path = Join-Path $rt 'user.env'
    $begin = '# >>> SPECTRE_BUILD_OPTIMIZATION'
    $end = '# <<< SPECTRE_BUILD_OPTIMIZATION'
    $lines = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $path) {
        foreach ($l in @(Get-Content -LiteralPath $path -ErrorAction SilentlyContinue)) { [void]$lines.Add([string]$l) }
    }
    $out = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($l in $lines) {
        $t = ([string]$l).Trim()
        if ($t -eq $begin) { $skip = $true; continue }
        if ($t -eq $end) { $skip = $false; continue }
        if (-not $skip) { [void]$out.Add([string]$l) }
    }
    $envMap = Get-OptimizeEnvMap $b
    if ($envMap.Count -gt 0) {
        if ($out.Count -gt 0 -and ([string]$out[$out.Count - 1]).Trim() -ne '') { [void]$out.Add('') }
        [void]$out.Add($begin)
        foreach ($key in @($envMap.Keys | Sort-Object)) { [void]$out.Add(('{0}={1}' -f $key, $envMap[$key])) }
        [void]$out.Add($end)
    }
    if ($out.Count -eq 0 -and -not (Test-Path -LiteralPath $path)) { return }
    [System.IO.File]::WriteAllLines($path, [string[]]$out, (New-Object System.Text.UTF8Encoding($true)))
}

function Get-LarpModsFolders($b) {
    $dirs = New-Object System.Collections.Generic.List[string]
    $rt = Get-RuntimePath $b
    if ($rt) { [void]$dirs.Add((Join-Path $rt 'mods')) }
    try {
        $exe = Get-ExePath $b
        if ($exe) {
            $d = Split-Path -Parent $exe
            if ($d) { [void]$dirs.Add((Join-Path $d 'mods')) }
        }
    } catch { }
    if ($env:LOCALAPPDATA) { [void]$dirs.Add((Join-Path $env:LOCALAPPDATA 'larp\mods')) }
    $seen = @{}
    $out = @()
    foreach ($d in $dirs) {
        $k = ([string]$d).ToLowerInvariant()
        if (-not $seen.ContainsKey($k)) { $seen[$k] = $true; $out += [string]$d }
    }
    return $out
}

function Get-LarpModsInfo($b) {
    $folders = @(Get-LarpModsFolders $b)
    $files = @()
    foreach ($d in $folders) {
        if (Test-Path -LiteralPath $d) {
            $files += @(Get-ChildItem -LiteralPath $d -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in @('.dll', '.asi') })
        }
    }
    return @{ Folders = $folders; Files = $files }
}

function Refresh-OptimizeMods {
    if (-not $ui.TxtOptimizeMods) { return }
    $b = Get-Build
    $info = Get-LarpModsInfo $b
    $count = @($info.Files).Count
    $folders = @($info.Folders).Count
    $ui.TxtOptimizeMods.Text = ((T 'optimize.mods.count') -f $count, $folders)
    if ($count -gt 0) {
        $names = @($info.Files | Select-Object -First 20 | ForEach-Object { $_.Name })
        $more = if ($count -gt 20) { ' ...' } else { '' }
        $ui.TxtOptimizeModsList.Text = ((T 'optimize.mods.list') -f (($names -join ', ') + $more)) + "`n" + (T 'optimize.mods.warn')
    } else {
        $ui.TxtOptimizeModsList.Text = (T 'optimize.mods.none')
    }
}

function Refresh-OptimizePage {
    if (-not $ui.PnlOptimize) { return }
    $ui.PnlOptimize.Children.Clear()
    $script:optimizeRows = @()
    $b = Get-Build
    if (-not $b) { return }
    $defs = @(Get-OptimizeOptionDefs $b)
    $supported = @($defs | Where-Object { Test-LarpOptimizeSupport $b $_ })
    $missing = @($defs | Where-Object { -not (Test-LarpOptimizeSupport $b $_) })
    if ($ui.TxtOptimizeBuild) { $ui.TxtOptimizeBuild.Text = ((T 'optimize.build') -f $b.name) }
    if ($ui.TxtOptimizeSupport) { $ui.TxtOptimizeSupport.Text = ((T 'optimize.support') -f $supported.Count, $defs.Count) }
    $lastGroup = ''
    foreach ($def in $supported) {
        $groupLabel = T ([string]$def.group)
        if ($groupLabel -and $groupLabel -ne $lastGroup) {
            $h = New-Object System.Windows.Controls.TextBlock
            $h.Text = $groupLabel
            $h.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFB15C')
            $h.FontFamily = 'Segoe UI'
            $h.FontSize = 11
            $h.FontWeight = 'Bold'
            $h.Margin = '0,8,0,4'
            [void]$ui.PnlOptimize.Children.Add($h)
            $lastGroup = $groupLabel
        }
        $row = New-Object System.Windows.Controls.Border
        $row.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#99110E1F')
        $row.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#22FFFFFF')
        $row.BorderThickness = '1'
        $row.CornerRadius = '8'
        $row.Padding = '12,8'
        $row.Margin = '0,0,0,6'
        $grid = New-Object System.Windows.Controls.Grid
        $c1 = New-Object System.Windows.Controls.ColumnDefinition
        $c2 = New-Object System.Windows.Controls.ColumnDefinition
        $c2.Width = [System.Windows.GridLength]::Auto
        $grid.ColumnDefinitions.Add($c1)
        $grid.ColumnDefinitions.Add($c2)
        $left = New-Object System.Windows.Controls.StackPanel
        $lab = New-Object System.Windows.Controls.TextBlock
        $lab.Text = T ([string]$def.title)
        $lab.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F2EFFA')
        $lab.FontFamily = 'Segoe UI'
        $lab.FontSize = 12
        $lab.FontWeight = 'SemiBold'
        $lab.TextWrapping = 'Wrap'
        [void]$left.Children.Add($lab)
        $desc = New-Object System.Windows.Controls.TextBlock
        $desc.Text = T ([string]$def.desc)
        $desc.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
        $desc.FontFamily = 'Segoe UI'
        $desc.FontSize = 10.5
        $desc.TextWrapping = 'Wrap'
        $desc.Margin = '0,2,0,0'
        [void]$left.Children.Add($desc)
        [System.Windows.Controls.Grid]::SetColumn($left, 0)
        [void]$grid.Children.Add($left)
        $inp = New-Object System.Windows.Controls.ComboBox
        $inp.Style = $win.FindResource('Combo')
        $inp.Width = 190
        $inp.VerticalAlignment = 'Center'
        $vals = if ([string]$def.kind -eq 'tristate') { @('auto', 'on', 'off') } else { @($def.choices) }
        foreach ($v in $vals) {
            $label = if ($v -eq 'auto') { T 'optimize.auto' } elseif ($v -eq 'on') { T 'optimize.on' } elseif ($v -eq 'off') { T 'optimize.off' } else { [string]$v }
            [void]$inp.Items.Add($label)
        }
        $cur = [string](Get-OptimizeValue $b $def)
        $idx = [Array]::IndexOf([string[]]$vals, $cur)
        if ($idx -lt 0) { $idx = 0 }
        $inp.SelectedIndex = $idx
        [System.Windows.Controls.Grid]::SetColumn($inp, 1)
        [void]$grid.Children.Add($inp)
        $row.Child = $grid
        [void]$ui.PnlOptimize.Children.Add($row)
        $script:optimizeRows += @{ Def = $def; Values = $vals; Combo = $inp }
    }
    if ($missing.Count -gt 0) {
        $t = New-Object System.Windows.Controls.TextBlock
        $t.Text = ((T 'optimize.missing') -f (($missing | ForEach-Object { $_.env }) -join ', '))
        $t.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
        $t.FontFamily = 'Segoe UI'
        $t.FontSize = 10.5
        $t.TextWrapping = 'Wrap'
        $t.Margin = '4,8,0,0'
        [void]$ui.PnlOptimize.Children.Add($t)
    }
    Refresh-OptimizeMods
}

function Save-OptimizePage {
    $b = Get-Build
    if (-not $b) { return }
    if (-not $script:optimizeRows) { Refresh-OptimizePage }
    foreach ($row in @($script:optimizeRows)) {
        $idx = [int]$row.Combo.SelectedIndex
        if ($idx -lt 0) { $idx = 0 }
        if ($idx -ge @($row.Values).Count) { $idx = 0 }
        Set-OptimizeValue $b $row.Def ([string]$row.Values[$idx])
    }
    Apply-OptimizeUserEnv $b
    Save-Config
    $msg = (T 'optimize.saved') -f $b.name
    if ($ui.TxtOptimizeStatus) { $ui.TxtOptimizeStatus.Text = $msg }
    Refresh-OptimizePage
    Show-Notification (T 'app.title') $msg 'success' 5
}

function Reset-OptimizePage {
    $b = Get-Build
    if (-not $b) { return }
    foreach ($def in @(Get-OptimizeOptionDefs $b)) { Set-OptimizeValue $b $def 'auto' }
    Apply-OptimizeUserEnv $b
    Save-Config
    if ($ui.TxtOptimizeStatus) { $ui.TxtOptimizeStatus.Text = (T 'optimize.resetDone') }
    Refresh-OptimizePage
}

function Apply-OptimizePreset([string]$name) {
    $b = Get-Build
    if (-not $b) { return }
    foreach ($def in @(Get-OptimizeOptionDefs $b)) {
        $value = 'auto'
        if ((Test-LarpOptimizeSupport $b $def)) {
            if ($name -eq 'performance') {
                switch ([string]$def.id) {
                    'cores' { $value = 'auto' }
                    'subrender' { $value = 'auto' }
                    'dstorage' { $value = 'auto' }
                    'submit_ahead' { $value = 'auto' }
                    'one_queue' { $value = 'auto' }
                    'native_mods' { $value = 'auto' }
                    'weather_fix' { $value = 'auto' }
                    'first_person' { $value = 'auto' }
                    'ultrawide' { $value = 'auto' }
                    default { $value = 'on' }
                }
            } elseif ($name -eq 'recommended') {
                switch ([string]$def.id) {
                    'cores' { $value = 'fast' }
                    'weather_fix' { $value = 'on' }
                }
            }
        }
        Set-OptimizeValue $b $def $value
    }
    Apply-OptimizeUserEnv $b
    Save-Config
    $label = if ($name -eq 'performance') { T 'optimize.performance' } else { T 'optimize.recommended' }
    $msg = (T 'optimize.presetDone') -f $label
    if ($ui.TxtOptimizeStatus) { $ui.TxtOptimizeStatus.Text = $msg }
    Refresh-OptimizePage
    Show-Notification (T 'app.title') $msg 'success' 5
}

function Open-LarpModsFolder {
    $b = Get-Build
    if (-not $b) { return }
    $rt = Get-RuntimePath $b
    if (-not $rt) { return }
    $dir = Join-Path $rt 'mods'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    Start-Process explorer.exe $dir
}

# ----- Mods catalogue (PortWatch, non-launcher mods) -----
function Get-ModCatalog {
    return @(
        @{ id='local-achievements'; repo='Kindeeer/local-achievements'; assetPattern='^local-achievements-.*\.zip$'; install='zip-mods-dll'; image='https://raw.githubusercontent.com/Kindeeer/local-achievements/main/assets/portwatch/banner.png'; nameKey='mods.localAchievements'; descKey='mods.localAchievementsDesc'; catKey='mods.cat.achievements' },
        @{ id='fp-drivecam'; repo='reqlay/fp-drivecam'; assetPattern='^fp_drivecam\.dll$'; install='dll'; fileName='fp_drivecam.dll'; image=''; nameKey='mods.fpDrivecam'; descKey='mods.fpDrivecamDesc'; catKey='mods.cat.camera' },
        @{ id='vodka-simulation-patch'; repo='luciadesanta/vodka-simulation-patch'; assetPattern='^VodkaSimulationPatch\.zip$'; install='tool-zip'; folder='VodkaSimulationPatch'; toolCmd='Launch-VodkaSimulationPatch.cmd'; image=''; nameKey='mods.simPatch'; descKey='mods.simPatchDesc'; catKey='mods.cat.fix' },
        @{ id='homestead'; repo='seven/homestead'; host='git.gtahub.st'; url='https://git.gtahub.st/seven/homestead'; assetPattern='^Homestead-.*-windows-x64\.zip$'; install='tool-zip'; folder='Homestead'; toolExe='Homestead.exe'; selfUpdate=$true; image='https://git.gtahub.st/seven/homestead/media/branch/main/assets/homes.jpg'; nameKey='mods.homestead'; descKey='mods.homesteadDesc'; catKey='mods.cat.gameplay'; openKey='mods.openSetup' }
    )
}

function Convert-PortWatchMod($m) {
    if (-not $m -or -not $m.id) { return $null }
    $apiId = [string]$m.id
    $forge = ([string]$m.forge).ToLowerInvariant()
    $hostName = ''
    switch ($forge) {
        'github' { $hostName = 'github.com' }
        'gitlab' { $hostName = 'gitlab.com' }
        'codeberg' { $hostName = 'codeberg.org' }
        'codefloe' { $hostName = 'codefloe.com' }
    }
    $category = if ($m.category) { [string]$m.category } else { 'other' }
    # Keep the Mods page safe for single-player: no launchers, mod menus or multiplayer mods.
    if ($category -in @('launchers', 'menus', 'multiplayer')) { return $null }
    foreach ($alsoCat in @($m.also)) {
        if (([string]$alsoCat).ToLowerInvariant() -in @('launchers', 'menus', 'multiplayer')) { return $null }
    }
    $works = @()
    foreach ($w in @($m.works)) {
        if ($w -and $w.build -and ([int]$w.yes -gt 0)) { $works += [string]$w.build }
    }
    $works = @($works | Sort-Object -Unique)
    $rels = @()
    try { $rels = @($m.releases | Sort-Object { try { [long]$_.publishedAt } catch { 0 } } -Descending) } catch { $rels = @($m.releases) }
    $ports = @()
    foreach ($r in $rels) { foreach ($p in @($r.ports)) { if ($p) { $ports += [string]$p } } }
    $ports = @($ports | Sort-Object -Unique)
    $latest = if ($rels.Count -gt 0 -and $rels[0].version) { [string]$rels[0].version } else { '' }
    $repoName = [string]$m.repo
    $repoUrl = if ($m.repoUrl) { [string]$m.repoUrl } elseif ($hostName -and $repoName) { "https://$hostName/$repoName" } else { '' }
    $image = ''
    if ($m.bannerUrl) { $image = [string]$m.bannerUrl }
    elseif ($m.iconUrl) { $image = [string]$m.iconUrl }
    elseif ($m.gh -and $m.gh.image) { $image = [string]$m.gh.image }
    $summary = if ($m.summary) { [string]$m.summary } elseif ($m.gh -and $m.gh.lead) { [string]$m.gh.lead } else { '' }
    $installable = ($hostName -eq 'github.com') -and ($repoName -match '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') -and [bool]$latest
    return @{
        id = 'pwmod-' + ($apiId -replace '[^A-Za-z0-9_.-]', '-')
        apiId = $apiId
        api = $true
        name = [string]$m.name
        summary = $summary
        description = $summary
        repo = $repoName
        host = $hostName
        forge = $forge
        repoUrl = $repoUrl
        category = $category
        also = @($m.also)
        works = @($works)
        ports = @($ports)
        latestVersion = $latest
        installable = $installable
        install = if ($installable) { 'portwatch-auto' } else { '' }
        assetPattern = '(?i)\.(zip|dll|asi|luau)$'
        image = $image
        likes = if ($m.likes) { [int]$m.likes } else { 0 }
        verified = [bool]$m.verified
        claimed = [bool]$m.claimed
        licence = [string]$m.licence
        catKey = 'mods.cat.' + $category
        nameKey = ''
        descKey = ''
    }
}
function Import-PortWatchModsJson([string]$json) {
    if (-not $json) { return $false }
    try {
        $data = $json | ConvertFrom-Json
        $list = @()
        $curatedRepos = @{}
        foreach ($cm in @(Get-ModCatalog)) {
            if ($cm.repo) { $curatedRepos[([string]$cm.repo).ToLowerInvariant()] = $true }
        }
        foreach ($m in @($data.mods)) {
            if ($m -and $m.repo -and $curatedRepos.ContainsKey(([string]$m.repo).ToLowerInvariant())) { continue }
            $nm = Convert-PortWatchMod $m
            if ($nm) { $list += $nm }
        }
        if ($list.Count -eq 0) { return $false }
        $script:pwMods = @($list)
        if ($data.updated) { $script:pwModsUpdated = [string]$data.updated }
        return $true
    } catch { return $false }
}
function Get-PortWatchModsCachePath { return (Join-Path $root 'cache\portwatch-mods.json') }
function Save-PortWatchModsCache([string]$json) {
    try {
        $p = Get-PortWatchModsCachePath
        $d = Split-Path -Parent $p
        if ($d) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
        [IO.File]::WriteAllText($p, $json, (New-Object Text.UTF8Encoding($false)))
    } catch { }
}
function Load-PortWatchModsCache {
    if (@($script:pwMods).Count -gt 0) { return $true }
    if ($script:pwModsCacheTried) { return $false }
    $script:pwModsCacheTried = $true
    try {
        $p = Get-PortWatchModsCachePath
        if (-not (Test-Path -LiteralPath $p)) { return $false }
        $raw = [IO.File]::ReadAllText($p)
        return (Import-PortWatchModsJson $raw)
    } catch { return $false }
}
function Get-PortWatchModCatalog {
    [void](Load-PortWatchModsCache)
    return @($script:pwMods)
}
function Get-PortWatchBuildAliases($b) {
    $ids = @()
    if (-not $b) { return @() }
    $bid = ([string]$script:buildId).Trim().ToLowerInvariant()
    $explicit = @{
        'vodkardna' = @('vodka-rdna', 'vodkardna')
        'vodkacontinued' = @('vodka-continued', 'vodkacontinued')
        'vodka' = @('vodka')
        'larpcity' = @('larpcity', 'cnf')
        'bogdy' = @('victory-bogdy', 'bogdy')
        'larp' = @('larp', 'larp-amd')
        'minixs' = @('minixs')
    }
    $hasPwId = $false
    if ($b.PSObject.Properties['portwatchId'] -and $b.portwatchId) {
        $pwid = ([string]$b.portwatchId).Trim().ToLowerInvariant()
        if ($pwid) { $ids += $pwid; $hasPwId = $true }
    }
    if ($explicit.ContainsKey($bid)) {
        $ids += $explicit[$bid]
    } elseif (-not $hasPwId) {
        # Generic fallback only when there is no explicit PortWatch id/alias.
        $raw = @([string]$script:buildId, [string]$b.name, [string]$b.process, [string]$b.updateRepo)
        foreach ($r in $raw) {
            if (-not $r) { continue }
            $s = ([string]$r).Trim().ToLowerInvariant()
            if (-not $s) { continue }
            $ids += ($s -replace '\s+', '-')
            if ($s -match '/') { $ids += (($s -split '/')[-1]) }
        }
    }
    return @($ids | Where-Object { $_ } | Sort-Object -Unique)
}
function Get-PortWatchModCompat($mod, $aliases) {
    $ports = @($mod.works) + @($mod.ports)
    foreach ($p in $ports) {
        if ($aliases -contains ([string]$p).ToLowerInvariant()) { return $true }
    }
    return $false
}

function Test-ModsSupported($b) {
    if (-not $b) { return $false }
    return (($b.launchMode -in @('cmd', 'vodka')) -or ($b.installer -in @('larpamd', 'larpcity', 'vodka')) -or ([string]$b.engine -eq 'vodka') -or ([string]$b.process -like 'vodka*'))
}

function Get-ModsDir($b) {
    if (-not $b) { return '' }
    $rt = Get-RuntimePath $b
    if (-not $rt) { $rt = Get-HomePath $b }
    if (-not $rt) {
        try {
            $exe = Get-ExePath $b
            if ($exe) { $rt = Split-Path -Parent $exe }
        } catch { }
    }
    if (-not $rt) { return '' }
    return (Join-Path $rt 'mods')
}

function Get-ModsStatePath($b) {
    $dir = Get-ModsDir $b
    if (-not $dir) { return '' }
    return (Join-Path $dir '.spectre-mods.json')
}

function Get-ModImageCacheDir($b) {
    $cache = Join-Path $root 'cache\mod-images'
    New-Item -ItemType Directory -Force -Path $cache | Out-Null
    return $cache
}

function Ensure-ModImage($b, $mod) {
    if (-not $mod.image) { return '' }
    $cache = Get-ModImageCacheDir $b
    if (-not $cache) { return '' }
    $ext = [IO.Path]::GetExtension(([Uri]$mod.image).AbsolutePath)
    if (-not $ext) { $ext = '.png' }
    $sha = [Security.Cryptography.SHA1]::Create()
    $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([string]$mod.image))).Replace('-', '').ToLowerInvariant()
    $path = Join-Path $cache ($hash + $ext)
    if ((Test-Path -LiteralPath $path) -and (Get-Item -LiteralPath $path).Length -gt 0) { return $path }
    $tmp = $path + '.tmp'
    try {
        Invoke-WebRequest -Uri $mod.image -OutFile $tmp -UseBasicParsing -TimeoutSec 12
        Move-Item -LiteralPath $tmp -Destination $path -Force
        return $path
    } catch {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        return ''
    }
}

function Read-ModsState($b) {
    $path = Get-ModsStatePath $b
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return ([pscustomobject]@{}) }
    try { return (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json) } catch { return ([pscustomobject]@{}) }
}

function Save-ModsState($b, $state) {
    $path = Get-ModsStatePath $b
    if (-not $path) { return }
    $dir = Split-Path -Parent $path
    if ($dir) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $state | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $path -Encoding UTF8
}

function Get-ModInstalled($b, [string]$id) {
    $state = Read-ModsState $b
    $p = $state.PSObject.Properties[$id]
    if ($p -and $p.Value) { return $p.Value }
    return $null
}

function Convert-ModVersion([string]$tag) {
    if (-not $tag) { return '' }
    return ($tag.Trim() -replace '^[vV]', '')
}

function Test-ModNewer([string]$latest, [string]$installed) {
    $l = Convert-ModVersion $latest
    $i = Convert-ModVersion $installed
    if (-not $i) { return $false }
    try { return ([version]$l -gt [version]$i) } catch { return ($l -ne $i) }
}

function Get-ModLatestTag([string]$repo, [string]$hostName = 'github.com') {
    if ($hostName -and $hostName -notmatch '(?i)^(www\.)?github\.com$') {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $rels = Invoke-RestMethod -Uri "https://$hostName/api/v1/repos/$repo/releases?limit=10" -Headers @{ 'User-Agent'='SpectreLauncherVI' } -TimeoutSec 8
            foreach ($r in @($rels)) {
                if ($r -and -not $r.draft -and $r.tag_name) { return [string]$r.tag_name }
            }
        } catch { }
        return ''
    }
    $tag = ''
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $req = [Net.HttpWebRequest]::Create("https://github.com/$repo/releases/latest")
        $req.AllowAutoRedirect = $false
        $req.UserAgent = 'SpectreLauncherVI'
        $req.Timeout = 4000
        $resp = $req.GetResponse()
        $loc = [string]$resp.Headers['Location']
        $resp.Close()
        if ($loc -match '/tag/([^/?#]+)') { $tag = [Uri]::UnescapeDataString($Matches[1]) }
    } catch { }
    if ($tag) { return $tag }
    # Repos with only pre-releases have no /releases/latest redirect: read the releases page.
    try {
        $html = (Invoke-WebRequest -Uri "https://github.com/$repo/releases" -UseBasicParsing -TimeoutSec 8).Content
        $m = [regex]::Match($html, '/releases/tag/([^"''?#<>\\]+)')
        if ($m.Success) { return [Uri]::UnescapeDataString($m.Groups[1].Value) }
    } catch { }
    return ''
}

function Get-ModAssetScore([string]$name, [string]$pattern = '') {
    if (-not $name) { return -1000 }
    $n = [IO.Path]::GetFileNameWithoutExtension($name)
    $ext = [IO.Path]::GetExtension($name).ToLowerInvariant()
    if ($ext -notin @('.zip', '.dll', '.asi', '.luau')) { return -1000 }
    if ($n -match '(?i)(sha256|checksum|sha1|md5)') { return -1000 }
    if ($name -match '(?i)(^|[-_. ])(source|src|linux|proton|macos|osx|darwin|debug|symbols|pdb)([-_. ]|$)') { return -1 }
    $score = 0
    if ($pattern -and ($name -match $pattern)) { $score += 20 }
    if ($ext -eq '.zip') { $score += 5 }
    elseif ($ext -in @('.dll', '.asi')) { $score += 4 }
    elseif ($ext -eq '.luau') { $score += 3 }
    if ($n -match '(?i)(win64|windows|win32|win-x64|win_x64|_win|[-_.]win([-_.]|$))') { $score += 10 }
    if ($n -match '(?i)(x64|amd64|64bit)') { $score += 2 }
    if ($n -match '(?i)(easysetup|easy-setup|installer|setup)') { $score -= 3 }
    if ($ext -eq '.luau' -and $n -match '(?i)(source|example)') { $score -= 10 }
    return $score
}

function Get-ModReleaseInfo($mod) {
    $hostName = if ($mod.host) { [string]$mod.host } else { 'github.com' }
    $assetPattern = if ($mod.assetPattern) { [string]$mod.assetPattern } else { '(?i)\.(zip|dll|asi|luau)$' }
    $tag = Get-ModLatestTag $mod.repo $hostName
    if (-not $tag) { throw (T 'mods.noRelease') }
    if ($hostName -notmatch '(?i)^(www\.)?github\.com$') {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $rels = @(Invoke-RestMethod -Uri "https://$hostName/api/v1/repos/$($mod.repo)/releases?limit=10" -Headers @{ 'User-Agent'='SpectreLauncherVI' } -TimeoutSec 25)
            $rel = @($rels | Where-Object { $_.tag_name -eq $tag }) | Select-Object -First 1
            if (-not $rel) { $rel = @($rels | Where-Object { -not $_.draft }) | Select-Object -First 1 }
            if ($rel) {
                $cands = @()
                foreach ($a in @($rel.assets)) {
                    $nm = [string]$a.name
                    if (-not $nm -or -not $a.browser_download_url) { continue }
                    $sc = Get-ModAssetScore $nm $assetPattern
                    if ($sc -ge 0) { $cands += [pscustomobject]@{ Asset = $a; Score = $sc; Name = $nm } }
                }
                if ($cands.Count -gt 0) {
                    $chosen = @($cands | Sort-Object Score -Descending | Select-Object -First 1)[0]
                    $sha = ''
                    try {
                        $sumAsset = @($rel.assets | Where-Object { $_.name -eq 'SHA256SUMS.txt' }) | Select-Object -First 1
                        if ($sumAsset -and $sumAsset.browser_download_url) {
                            $sumContent = (Invoke-WebRequest -Uri $sumAsset.browser_download_url -UseBasicParsing -TimeoutSec 15).Content
                            $sumText = if ($sumContent -is [byte[]]) { [Text.Encoding]::UTF8.GetString($sumContent) } else { [string]$sumContent }
                            foreach ($line in ($sumText -split "`r?`n")) {
                                if ($line -match '^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$') {
                                    if ($Matches[2].Trim() -eq [string]$chosen.Name) { $sha = $Matches[1].ToUpperInvariant(); break }
                                }
                            }
                        }
                    } catch { }
                    return @{ Tag = $tag; Url = [string]$chosen.Asset.browser_download_url; Name = [string]$chosen.Name; Sha256 = $sha }
                }
            }
        } catch { }
        throw (T 'mods.noRelease')
    }
    $escapedTag = [Uri]::EscapeDataString($tag)
    $url = "https://github.com/$($mod.repo)/releases/expanded_assets/$escapedTag"
    $html = (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 25).Content
    $cands = @()
    foreach ($m in [regex]::Matches($html, 'href="([^"]*?/releases/download/[^"]+)"')) {
        $link = $m.Groups[1].Value
        $full = if ($link -match '^https?://') { $link } else { 'https://github.com' + $link }
        $name = [Uri]::UnescapeDataString([IO.Path]::GetFileName($full))
        $sc = Get-ModAssetScore $name $assetPattern
        if ($sc -ge 0) { $cands += [pscustomobject]@{ Name = $name; Url = $full; Score = $sc } }
    }
    if ($cands.Count -gt 0) {
        $pick = @($cands | Sort-Object Score -Descending | Select-Object -First 1)[0]
        return @{ Tag = $tag; Url = [string]$pick.Url; Name = [string]$pick.Name }
    }
    throw (T 'mods.noRelease')
}

function Get-ModUpdateCount {
    $b = Get-Build
    if (-not $b) { return 0 }
    $state = Read-ModsState $b
    $count = 0
    $seen = @{}
    foreach ($mod in @(Get-ModCatalog)) {
        if ($mod.selfUpdate) { continue }
        $id = [string]$mod.id
        $seen[$id] = $true
        $ip = $state.PSObject.Properties[$id]
        $inst = if ($ip) { $ip.Value } else { $null }
        $latest = $script:modLatest[$id]
        if ($inst -and $latest -and (Test-ModNewer $latest $inst.version)) { $count++ }
    }
    foreach ($mod in @(Get-PortWatchModCatalog)) {
        $id = [string]$mod.id
        if ($seen.ContainsKey($id)) { continue }
        $ip = $state.PSObject.Properties[$id]
        if (-not $ip -or -not $ip.Value) { continue }
        $inst = $ip.Value
        $latest = [string]$script:modLatest[$id]
        if (-not $latest) { $latest = [string]$mod.latestVersion }
        if ($latest -and (Test-ModNewer $latest $inst.version)) { $count++ }
    }
    return $count
}

function Sync-PortWatchModUpdates {
    $b = Get-Build
    if (-not $b) { return 0 }
    $state = Read-ModsState $b
    foreach ($mod in @(Get-PortWatchModCatalog)) {
        $id = [string]$mod.id
        $ip = $state.PSObject.Properties[$id]
        if ($ip -and $ip.Value -and $mod.latestVersion) { $script:modLatest[$id] = [string]$mod.latestVersion }
    }
    $n = Get-ModUpdateCount
    if ($ui.TxtModsStatus -and $ui.TxtModsStatus.Text -eq (T 'mods.checking')) {
        if ($n -gt 0) { $ui.TxtModsStatus.Text = ((T 'mods.updatesAvailable') -f $n) }
        else { $ui.TxtModsStatus.Text = (T 'mods.desc') }
    }
    try { if ($ui.PageMods -and $ui.PageMods.Visibility -eq 'Visible') { Refresh-ModsPage } } catch { }
    return $n
}

function Fill-ModsCategoryCombo {
    if (-not $ui.CmbModsCategory) { return }
    $old = $script:suppressComboEvents
    $script:suppressComboEvents = $true
    try {
        $sel = ''
        if ($ui.CmbModsCategory.SelectedIndex -ge 0) {
            $cur = $ui.CmbModsCategory.SelectedItem
            if ($cur -is [System.Windows.Controls.ComboBoxItem]) { $sel = [string]$cur.Tag }
        }
        $ui.CmbModsCategory.Items.Clear()
        $all = New-Object System.Windows.Controls.ComboBoxItem
        $all.Content = T 'mods.catAll'; $all.Tag = ''
        [void]$ui.CmbModsCategory.Items.Add($all)
        foreach ($cat in @('fun', 'other', 'hooks', 'graphics', 'fixes')) {
            $ci = New-Object System.Windows.Controls.ComboBoxItem
            $ci.Content = T ('mods.cat.' + $cat); $ci.Tag = $cat
            [void]$ui.CmbModsCategory.Items.Add($ci)
        }
        $idx = 0
        for ($i = 0; $i -lt $ui.CmbModsCategory.Items.Count; $i++) {
            $it = $ui.CmbModsCategory.Items[$i]
            if ($it -is [System.Windows.Controls.ComboBoxItem] -and ([string]$it.Tag -eq $sel)) { $idx = $i; break }
        }
        $ui.CmbModsCategory.SelectedIndex = $idx
    } finally { $script:suppressComboEvents = $old }
}

function Start-ModUpdateCheck {
    $b = Get-Build
    if (-not $b -or -not (Test-ModsSupported $b)) { return }
    if ($ui.TxtModsStatus) { $ui.TxtModsStatus.Text = (T 'mods.checking') }
    $map = @{}
    $state = Read-ModsState $b
    foreach ($mod in @(Get-ModCatalog)) {
        if ($mod.selfUpdate) { continue }
        $inst = $state.PSObject.Properties[$mod.id]
        if (-not $inst -or -not $inst.Value) { continue }
        $hostName = if ($mod.host) { [string]$mod.host } else { 'github.com' }
        $tag = Get-ModLatestTag $mod.repo $hostName
        if ($tag) { $map[[string]$mod.id] = $tag }
    }
    foreach ($mod in @(Get-PortWatchModCatalog)) {
        $inst = $state.PSObject.Properties[$mod.id]
        if (-not $inst -or -not $inst.Value) { continue }
        if ($mod.latestVersion) { $map[[string]$mod.id] = [string]$mod.latestVersion }
    }
    $script:modLatest = $map
    $n = Get-ModUpdateCount
    if ($ui.TxtModsStatus) {
        if ($n -gt 0) { $ui.TxtModsStatus.Text = ((T 'mods.updatesAvailable') -f $n) }
        elseif (@($state.PSObject.Properties).Count -gt 0) { $ui.TxtModsStatus.Text = (T 'mods.upToDate') }
        else { $ui.TxtModsStatus.Text = (T 'mods.desc') }
    }
    try { if ($ui.PageMods -and $ui.PageMods.Visibility -eq 'Visible') { Refresh-ModsPage } } catch { }
    if ($n -gt 0 -and -not $script:modUpdatesNotified) {
        $script:modUpdatesNotified = $true
        Show-Notification (T 'app.title') ((T 'mods.updatesAvailable') -f $n) 'info' 10 (T 'mods.open') { Show-Page 'mods' }
    }
}

function Open-ModsFolder {
    $b = Get-Build
    $dir = Get-ModsDir $b
    if (-not $dir) { return }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    Start-Process explorer.exe $dir
}

function Open-ModTool($mod) {
    $modsDir = Get-ModsDir (Get-Build)
    if (-not $modsDir) { return }
    $dir = Join-Path $modsDir ([string]$mod.folder)
    if ($mod.toolExe) {
        $exe = Join-Path $dir ([string]$mod.toolExe)
        if (Test-Path -LiteralPath $exe) {
            Start-Process -FilePath $exe -WorkingDirectory $dir
            return
        }
    }
    if ($mod.toolCmd) {
        $cmd = Join-Path $dir ([string]$mod.toolCmd)
        if (Test-Path -LiteralPath $cmd) { Start-Process $cmd; return }
    }
    if (Test-Path -LiteralPath $dir) { Start-Process explorer.exe $dir }
}

function Expand-PortWatchModPackage([string]$zipPath, [string]$runtimeRoot, [string]$modsDir) {
    if (-not $zipPath -or -not (Test-Path -LiteralPath $zipPath)) { throw (T 'mods.noRelease') }
    if (-not $runtimeRoot) { $runtimeRoot = Split-Path -Parent $modsDir }
    $stage = Join-Path $env:TEMP ('spectre-mod-stage-' + [guid]::NewGuid().ToString('N'))
    try {
        Expand-Archive -LiteralPath $zipPath -DestinationPath $stage -Force
        $root = $stage
        $items = @(Get-ChildItem -LiteralPath $root -Force -ErrorAction SilentlyContinue)
        $dirs = @($items | Where-Object { $_.PSIsContainer })
        $filesTop = @($items | Where-Object { -not $_.PSIsContainer })
        # Unwrap a single top-level package folder (e.g. ModName/ModName.dll).
        if ($filesTop.Count -eq 0 -and $dirs.Count -eq 1) {
            $root = $dirs[0].FullName
            $items = @(Get-ChildItem -LiteralPath $root -Force -ErrorAction SilentlyContinue)
            $dirs = @($items | Where-Object { $_.PSIsContainer })
            $filesTop = @($items | Where-Object { -not $_.PSIsContainer })
        }
        # Packages with an install/setup script and a payload "files" folder (e.g. DriveHUD).
        $filesDir = Join-Path $root 'files'
        if (Test-Path -LiteralPath $filesDir -PathType Container) {
            $hasSetup = @($filesTop | Where-Object { $_.Name -match '(?i)(^|[-_. ])(install|uninstall|setup)([-_. ]|$)|\.(cmd|bat|ps1|sh)$' }).Count -gt 0
            $payload = @(Get-ChildItem -LiteralPath $filesDir -Force -ErrorAction SilentlyContinue)
            $payloadHasMod = @($payload | Where-Object { $_.PSIsContainer -or $_.Extension -match '(?i)^\.(dll|asi|luau|ini)$' }).Count -gt 0
            $payloadHasSetup = @($payload | Where-Object { -not $_.PSIsContainer -and $_.Name -match '(?i)^(install|uninstall|setup)\.(cmd|bat|ps1|sh)$' }).Count -gt 0
            if (($hasSetup -or $payloadHasSetup) -and $payloadHasMod) {
                $root = $filesDir
                $items = $payload
                $dirs = @($items | Where-Object { $_.PSIsContainer })
                $filesTop = @($items | Where-Object { -not $_.PSIsContainer })
            }
        }
        $destMap = @{
            'mods' = $modsDir
            'plugins' = (Join-Path $runtimeRoot 'plugins')
            'scripts' = (Join-Path $runtimeRoot 'scripts')
            'shader-replace' = (Join-Path $runtimeRoot 'shader-replace')
        }
        $installed = @()
        $handled = @{}
        foreach ($subName in @('mods', 'plugins', 'scripts', 'shader-replace')) {
            $subPath = Join-Path $root $subName
            if (Test-Path -LiteralPath $subPath -PathType Container) {
                $dest = $destMap[$subName]
                New-Item -ItemType Directory -Force -Path $dest | Out-Null
                foreach ($it in @(Get-ChildItem -LiteralPath $subPath -Force -ErrorAction SilentlyContinue)) {
                    $target = Join-Path $dest $it.Name
                    if ($it.PSIsContainer) { Copy-Item -LiteralPath $it.FullName -Destination $target -Recurse -Force }
                    else { Copy-Item -LiteralPath $it.FullName -Destination $target -Force }
                    $installed += ($subName + '/' + $it.Name)
                }
                $handled[$subName.ToLowerInvariant()] = $true
            }
        }
        $looseModBases = @()
        foreach ($f in @($filesTop)) {
            $ext = $f.Extension.ToLowerInvariant()
            if ($ext -in @('.dll', '.asi')) {
                New-Item -ItemType Directory -Force -Path $modsDir | Out-Null
                Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $modsDir $f.Name) -Force
                $installed += ('mods/' + $f.Name)
                $looseModBases += $f.BaseName.ToLowerInvariant()
                $handled[$f.Name.ToLowerInvariant()] = $true
            } elseif ($ext -eq '.luau') {
                $sd = Join-Path $runtimeRoot 'scripts'
                New-Item -ItemType Directory -Force -Path $sd | Out-Null
                Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $sd $f.Name) -Force
                $installed += ('scripts/' + $f.Name)
                $handled[$f.Name.ToLowerInvariant()] = $true
            }
        }
        # Companion config files next to a loose DLL/ASI (e.g. Tempo.ini).
        foreach ($f in @($filesTop)) {
            $key = $f.Name.ToLowerInvariant()
            if ($handled.ContainsKey($key)) { continue }
            $ext = $f.Extension.ToLowerInvariant()
            if ($ext -notin @('.ini', '.json', '.cfg', '.conf', '.toml', '.yaml', '.yml')) { continue }
            if ($looseModBases -contains $f.BaseName.ToLowerInvariant()) {
                Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $modsDir $f.Name) -Force
                $installed += ('mods/' + $f.Name)
                $handled[$key] = $true
            }
        }
        # Remaining payload folders (RAGE mounts, resources) go into mods; docs/setup folders are skipped.
        foreach ($d in @($dirs)) {
            $key = $d.Name.ToLowerInvariant()
            if ($handled.ContainsKey($key)) { continue }
            if ($d.Name -match '(?i)^(files|licenses?|licences?|docs?|examples?|linux|macos|proton|\.git|\.github)$') { continue }
            New-Item -ItemType Directory -Force -Path $modsDir | Out-Null
            Copy-Item -LiteralPath $d.FullName -Destination (Join-Path $modsDir $d.Name) -Recurse -Force
            $installed += ($d.Name + '/')
        }
        if (@($installed).Count -eq 0) { throw (T 'mods.noRelease') }
        return @($installed | Sort-Object -Unique)
    } finally {
        if ($stage -and (Test-Path -LiteralPath $stage)) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Install-Mod($mod) {
    $b = Get-Build
    if (-not $b) { return }
    if (-not (Test-ModsSupported $b)) { Show-Notification (T 'app.title') (T 'mods.notSupported') 'warning' 8; return }
    $dir = Get-ModsDir $b
    if (-not $dir) { Show-Notification (T 'app.title') (T 'mods.requiresRuntime') 'warning' 8; return }
    if (-not (Test-Path -LiteralPath (Get-ExePath $b))) {
        Show-Notification (T 'app.title') ((T 'msg.exeMissing') -f $b.name) 'warning' 8
        return
    }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        Show-Notification (T 'app.title') (T 'mods.closeGame') 'warning' 8
        return
    }
    $wasInstalled = [bool](Get-ModInstalled $b $mod.id)
    $displayName = if ($mod.nameKey) { T $mod.nameKey } else { [string]$mod.name }
    $tmp = ''
    $stage = ''
    try {
        if ($ui.TxtModsStatus) { $ui.TxtModsStatus.Text = (T 'mods.checking') }
        $rel = Get-ModReleaseInfo $mod
        $ext = [IO.Path]::GetExtension($rel.Name)
        $tmp = Join-Path $env:TEMP ('spectre-mod-' + [guid]::NewGuid().ToString('N') + $ext)
        Invoke-DownloadWithProgress $rel.Url $tmp ($displayName + ' ' + $rel.Tag) ([string]$rel.Sha256)
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $files = @()
        if ($mod.install -eq 'dll') {
            $target = Join-Path $dir ([string]$mod.fileName)
            Copy-Item -LiteralPath $tmp -Destination $target -Force
            $files = @([IO.Path]::GetFileName($target))
        } elseif ($mod.install -eq 'portwatch-auto') {
            $ext = [IO.Path]::GetExtension([string]$rel.Name).ToLowerInvariant()
            $runtimeRoot = Split-Path -Parent $dir
            if ($ext -eq '.dll' -or $ext -eq '.asi') {
                $target = Join-Path $dir ([IO.Path]::GetFileName([string]$rel.Name))
                Copy-Item -LiteralPath $tmp -Destination $target -Force
                $files = @('mods/' + [IO.Path]::GetFileName($target))
            } elseif ($ext -eq '.luau') {
                $scriptsDir = Join-Path $runtimeRoot 'scripts'
                New-Item -ItemType Directory -Force -Path $scriptsDir | Out-Null
                $target = Join-Path $scriptsDir ([IO.Path]::GetFileName([string]$rel.Name))
                Copy-Item -LiteralPath $tmp -Destination $target -Force
                $files = @('scripts/' + [IO.Path]::GetFileName($target))
            } else {
                $files = @(Expand-PortWatchModPackage $tmp $runtimeRoot $dir)
            }
        } elseif ($mod.install -eq 'zip-mods-dll' -or $mod.install -eq 'tool-zip') {
            $stage = Join-Path $env:TEMP ('spectre-mod-stage-' + [guid]::NewGuid().ToString('N'))
            Expand-Archive -LiteralPath $tmp -DestinationPath $stage -Force
            if ($mod.install -eq 'zip-mods-dll') {
                $dlls = @(Get-ChildItem -LiteralPath $stage -Recurse -File -Filter '*.dll' -ErrorAction SilentlyContinue | Where-Object { $_.DirectoryName -match '(?i)\\mods($|\\)' })
                if ($dlls.Count -eq 0) { $dlls = @(Get-ChildItem -LiteralPath $stage -Recurse -File -Filter '*.dll' -ErrorAction SilentlyContinue) }
                foreach ($dll in $dlls) {
                    $target = Join-Path $dir $dll.Name
                    Copy-Item -LiteralPath $dll.FullName -Destination $target -Force
                    $files += $dll.Name
                }
            } else {
                $target = Join-Path $dir ([string]$mod.folder)
                if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
                New-Item -ItemType Directory -Force -Path $target | Out-Null
                $root = $stage
                $sub = @(Get-ChildItem -LiteralPath $stage -Directory -ErrorAction SilentlyContinue)
                if ($sub.Count -eq 1 -and -not (Get-ChildItem -LiteralPath $stage -File -ErrorAction SilentlyContinue)) { $root = $sub[0].FullName }
                Get-ChildItem -LiteralPath $root -Force | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $target -Recurse -Force }
                $files = @(Get-ChildItem -LiteralPath $target -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
            }
        }
        if (@($files).Count -eq 0) { throw (T 'mods.noRelease') }
        $state = Read-ModsState $b
        $obj = [pscustomobject]@{
            version = (Convert-ModVersion $rel.Tag)
            tag = [string]$rel.Tag
            installedAt = (Get-Date).ToString('o')
            files = @($files)
        }
        $state | Add-Member -NotePropertyName $mod.id -NotePropertyValue $obj -Force
        Save-ModsState $b $state
        $script:modLatest[$mod.id] = [string]$rel.Tag
        $msg = if ($wasInstalled) { (T 'mods.updateDone') -f $displayName, (Convert-ModVersion $rel.Tag) } else { (T 'mods.installDone') -f $displayName, (Convert-ModVersion $rel.Tag) }
        if ($ui.TxtModsStatus) { $ui.TxtModsStatus.Text = $msg }
        Refresh-ModsPage
        Show-Notification (T 'app.title') $msg 'success' 8
        if ($mod.install -eq 'tool-zip' -and $mod.toolExe) {
            $toolDir = Join-Path $dir ([string]$mod.folder)
            $toolPath = Join-Path $toolDir ([string]$mod.toolExe)
            if (Test-Path -LiteralPath $toolPath) {
                try { Start-Process -FilePath $toolPath -WorkingDirectory $toolDir }
                catch { try { Start-Process explorer.exe $toolDir } catch { } }
            }
        }
    } catch {
        $msg = (T 'mods.error') -f $_.Exception.Message
        if ($ui.TxtModsStatus) { $ui.TxtModsStatus.Text = $msg }
        Show-Notification (T 'app.title') $msg 'error' 10
    } finally {
        if ($tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        if ($stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Refresh-ModsPage {
    if (-not $ui.PnlMods) { return }
    $ui.PnlMods.Children.Clear()
    $b = Get-Build
    if (-not $b) { return }
    if (-not (Test-ModsSupported $b)) {
        $t = New-Object System.Windows.Controls.TextBlock
        $t.Text = T 'mods.notSupported'
        $t.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
        $t.FontFamily = 'Segoe UI'
        $t.FontSize = 11
        $t.TextWrapping = 'Wrap'
        [void]$ui.PnlMods.Children.Add($t)
        return
    }
    $dir = Get-ModsDir $b
    if (-not $dir) {
        $t = New-Object System.Windows.Controls.TextBlock
        $t.Text = T 'mods.requiresRuntime'
        $t.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
        $t.FontSize = 11
        [void]$ui.PnlMods.Children.Add($t)
        return
    }
    if ($ui.TxtModsStatus -and -not $ui.TxtModsStatus.Text) { $ui.TxtModsStatus.Text = (T 'mods.desc') }
    $modsState = Read-ModsState $b
    $search = ''
    if ($ui.TxtModsSearch) { $search = ([string]$ui.TxtModsSearch.Text).Trim().ToLowerInvariant() }
    $catFilter = ''
    if ($ui.CmbModsCategory -and $ui.CmbModsCategory.SelectedIndex -ge 0) {
        $ci0 = $ui.CmbModsCategory.SelectedItem
        if ($ci0 -is [System.Windows.Controls.ComboBoxItem]) { $catFilter = [string]$ci0.Tag }
    }
    $onlyCompat = $true
    if ($ui.ChkModsCompatible) { $onlyCompat = [bool]$ui.ChkModsCompatible.IsChecked }
    $showCurated = (-not $search) -and (-not $catFilter)
    if ($showCurated) {
        $curSection = New-Object System.Windows.Controls.StackPanel
        $curHdr = New-Object System.Windows.Controls.TextBlock
        $curHdr.Text = T 'mods.curatedTitle'
        $curHdr.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F2EFFA')
        $curHdr.FontFamily = 'Segoe UI'
        $curHdr.FontSize = 12.5
        $curHdr.FontWeight = 'SemiBold'
        $curHdr.Margin = '0,0,0,8'
        [void]$curSection.Children.Add($curHdr)
        $curWrap = New-Object System.Windows.Controls.WrapPanel
        [void]$curSection.Children.Add($curWrap)
        foreach ($mod in @(Get-ModCatalog)) {
        $ip = $modsState.PSObject.Properties[[string]$mod.id]
        $inst = if ($ip) { $ip.Value } else { $null }
        $latest = [string]$script:modLatest[$mod.id]
        $hasUpdate = [bool]($inst -and $latest -and (Test-ModNewer $latest $inst.version))
        $card = New-Object System.Windows.Controls.Border
        $card.Width = 300
        $card.Margin = '0,0,10,10'
        $card.Padding = '0'
        $card.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#99110E1F')
        $card.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#22FFFFFF')
        $card.BorderThickness = '1'
        $card.CornerRadius = '10'
        $sp = New-Object System.Windows.Controls.StackPanel
        $imgBorder = New-Object System.Windows.Controls.Border
        $imgBorder.Height = 96
        $imgBorder.CornerRadius = '9,9,0,0'
        $imgBorder.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FF2A2445')
        $imgOk = $false
        if ($mod.image) {
            try {
                $imgPath = Ensure-ModImage $b $mod
                if ($imgPath) {
                    $bi = New-Object System.Windows.Media.Imaging.BitmapImage
                    $bi.BeginInit()
                    $bi.UriSource = [Uri]$imgPath
                    $bi.CacheOption = 'OnLoad'
                    $bi.EndInit()
                    $img = New-Object System.Windows.Controls.Image
                    $img.Source = $bi
                    $img.Stretch = 'UniformToFill'
                    $imgBorder.Child = $img
                    $imgOk = $true
                }
            } catch { }
        }
        if (-not $imgOk) {
            $ph = New-Object System.Windows.Controls.TextBlock
            $ph.Text = (T $mod.nameKey).Substring(0, [Math]::Min(2, (T $mod.nameKey).Length)).ToUpperInvariant()
            $ph.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CFCBE6')
            $ph.FontFamily = 'Segoe UI'
            $ph.FontSize = 26
            $ph.FontWeight = 'Bold'
            $ph.HorizontalAlignment = 'Center'
            $ph.VerticalAlignment = 'Center'
            $imgBorder.Child = $ph
        }
        [void]$sp.Children.Add($imgBorder)
        $body = New-Object System.Windows.Controls.StackPanel
        $body.Margin = '12,10,12,12'
        $cat = New-Object System.Windows.Controls.TextBlock
        $cat.Text = (T $mod.catKey).ToUpperInvariant()
        $cat.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFB15C')
        $cat.FontFamily = 'Segoe UI'
        $cat.FontSize = 9.5
        $cat.FontWeight = 'Bold'
        [void]$body.Children.Add($cat)
        $name = New-Object System.Windows.Controls.TextBlock
        $name.Text = T $mod.nameKey
        $name.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F2EFFA')
        $name.FontFamily = 'Segoe UI'
        $name.FontSize = 13
        $name.FontWeight = 'SemiBold'
        $name.Margin = '0,3,0,0'
        [void]$body.Children.Add($name)
        $desc = New-Object System.Windows.Controls.TextBlock
        $desc.Text = T $mod.descKey
        $desc.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
        $desc.FontFamily = 'Segoe UI'
        $desc.FontSize = 10.5
        $desc.TextWrapping = 'Wrap'
        $desc.Margin = '0,4,0,0'
        [void]$body.Children.Add($desc)
        $status = New-Object System.Windows.Controls.TextBlock
        $statusText = if ($inst) { (T 'mods.installed') -f $inst.version } else { (T 'mods.notInstalled') }
        if ($inst -and $mod.toolExe) { $statusText = (T 'mods.setupReady') -f $inst.version }
        if ($hasUpdate) { $statusText += ' - ' + ((T 'mods.updateAvailable') -f $latest) }
        $status.Text = $statusText
        $status.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString($(if ($hasUpdate) { '#FFB15C' } else { '#A9A4C4' }))
        $status.FontFamily = 'Segoe UI'
        $status.FontSize = 10
        $status.TextWrapping = 'Wrap'
        $status.Margin = '0,6,0,0'
        [void]$body.Children.Add($status)
        $buttons = New-Object System.Windows.Controls.WrapPanel
        $buttons.Margin = '0,8,0,0'
        $primary = $null
        if (-not $inst -or $hasUpdate) {
            $primary = New-Object System.Windows.Controls.Button
            $primary.Style = $win.FindResource('Btn')
            $primary.Content = if ($hasUpdate) { T 'mods.update' } else { T 'mods.install' }
            $primary.Height = 28
            $primary.FontSize = 11
            $primary.Margin = '0,0,6,6'
            $primary.Add_Click({ param($s, $e) Install-Mod $mod }.GetNewClosure())
            [void]$buttons.Children.Add($primary)
        }
        if ($inst -and $mod.install -eq 'tool-zip') {
            $openTool = New-Object System.Windows.Controls.Button
            $openTool.Style = $win.FindResource('Btn')
            $openTool.Content = T $(if ($mod.openKey) { [string]$mod.openKey } else { 'mods.openTool' })
            $openTool.Height = 28
            $openTool.FontSize = 11
            $openTool.Margin = '0,0,6,6'
            $openTool.Add_Click({ param($s, $e) Open-ModTool $mod }.GetNewClosure())
            [void]$buttons.Children.Add($openTool)
        }
        $repoBtn = New-Object System.Windows.Controls.Button
        $repoBtn.Style = $win.FindResource('Btn')
        $repoBtn.Content = T 'mods.repo'
        $repoBtn.Height = 28
        $repoBtn.FontSize = 11
        $repoBtn.Margin = '0,0,6,6'
        $repoUrl = if ($mod.url) { [string]$mod.url } elseif ($mod.host -and ([string]$mod.host) -notmatch '(?i)^(www\.)?github\.com$') { "https://$($mod.host)/$($mod.repo)" } else { "https://github.com/$($mod.repo)" }
        $repoBtn.Add_Click({ param($s, $e) Start-Process $repoUrl }.GetNewClosure())
        [void]$buttons.Children.Add($repoBtn)
        [void]$body.Children.Add($buttons)
        [void]$sp.Children.Add($body)
        $card.Child = $sp
        [void]$curWrap.Children.Add($card)
        }
        [void]$ui.PnlMods.Children.Add($curSection)
    }

    # PortWatch API catalogue (live data, filtered by selected build)
    $apiMods = @(Get-PortWatchModCatalog)
    $aliases = @(Get-PortWatchBuildAliases $b)
    $buildName = [string]$b.name
    $curatedRepos = @{}
    foreach ($cm in @(Get-ModCatalog)) { if ($cm.repo) { $curatedRepos[([string]$cm.repo).ToLowerInvariant()] = $true } }
    $rows = @()
    foreach ($mod in $apiMods) {
        if (-not $mod) { continue }
        if ($curatedRepos.ContainsKey(([string]$mod.repo).ToLowerInvariant())) { continue }
        if ($search) {
            $hay = (([string]$mod.name) + ' ' + ([string]$mod.repo) + ' ' + ([string]$mod.summary) + ' ' + ([string]$mod.apiId)).ToLowerInvariant()
            if ($hay -notmatch [regex]::Escape($search)) { continue }
        }
        if ($catFilter) {
            $cats = @([string]$mod.category) + @($mod.also | ForEach-Object { [string]$_ })
            if ($cats -notcontains $catFilter) { continue }
        }
        $compat = Get-PortWatchModCompat $mod $aliases
        if ($onlyCompat -and -not $compat) { continue }
        $rows += [pscustomobject]@{ Mod = $mod; Compat = $compat }
    }
    $total = $rows.Count
    $compatTotal = @($rows | Where-Object { $_.Compat }).Count
    $sortedRows = @($rows | Sort-Object @{Expression={ if ($_.Compat) { 0 } else { 1 } }}, @{Expression={ if ($_.Mod.verified) { 0 } else { 1 } }}, @{Expression={ -[int]$_.Mod.likes }})
    $limit = 40
    $pwSection = New-Object System.Windows.Controls.StackPanel
    $pwSection.Margin = '0,6,0,0'
    if ($showCurated) {
        $sep = New-Object System.Windows.Controls.Border
        $sep.Height = 1
        $sep.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#22FFFFFF')
        $sep.Margin = '0,2,0,12'
        [void]$pwSection.Children.Add($sep)
    }
    $hdr = New-Object System.Windows.Controls.TextBlock
    $hdr.Text = (T 'mods.portwatchTitle') + ' - ' + ((T 'mods.portwatchShown') -f ([Math]::Min($limit, $total)), $total, $compatTotal, $buildName)
    $hdr.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F2EFFA')
    $hdr.FontFamily = 'Segoe UI'
    $hdr.FontSize = 12.5
    $hdr.FontWeight = 'SemiBold'
    $hdr.TextWrapping = 'Wrap'
    $hdr.Margin = '0,0,0,8'
    [void]$pwSection.Children.Add($hdr)
    if ($apiMods.Count -eq 0) {
        $ld = New-Object System.Windows.Controls.TextBlock
        $ld.Text = T 'mods.portwatchLoading'
        $ld.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
        $ld.FontSize = 11
        $ld.Margin = '0,0,0,8'
        [void]$pwSection.Children.Add($ld)
        [void]$ui.PnlMods.Children.Add($pwSection)
    } elseif ($total -eq 0) {
        $emp = New-Object System.Windows.Controls.TextBlock
        $emp.Text = T 'mods.portwatchEmpty'
        $emp.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
        $emp.FontSize = 11
        $emp.Margin = '0,0,0,8'
        [void]$pwSection.Children.Add($emp)
        [void]$ui.PnlMods.Children.Add($pwSection)
    } else {
        $pwWrap = New-Object System.Windows.Controls.WrapPanel
        [void]$pwSection.Children.Add($pwWrap)
        [void]$ui.PnlMods.Children.Add($pwSection)
        foreach ($row in @($sortedRows | Select-Object -First $limit)) {
            $mod = $row.Mod
            $ip = $modsState.PSObject.Properties[[string]$mod.id]
            $inst = if ($ip) { $ip.Value } else { $null }
            $latest = [string]$script:modLatest[$mod.id]
            if (-not $latest) { $latest = [string]$mod.latestVersion }
            $hasUpdate = [bool]($inst -and $latest -and (Test-ModNewer $latest $inst.version))
            $card = New-Object System.Windows.Controls.Border
            $card.Width = 300
            $card.Margin = '0,0,10,10'
            $card.Padding = '0'
            $card.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#99110E1F')
            $card.BorderBrush = [System.Windows.Media.BrushConverter]::new().ConvertFromString($(if ($row.Compat) { '#5534D399' } else { '#22FFFFFF' }))
            $card.BorderThickness = '1'
            $card.CornerRadius = '10'
            $sp = New-Object System.Windows.Controls.StackPanel
            $body = New-Object System.Windows.Controls.StackPanel
            $body.Margin = '12,10,12,12'
            $cat = New-Object System.Windows.Controls.TextBlock
            $catKey = if ($mod.catKey) { [string]$mod.catKey } else { 'mods.cat.other' }
            $cat.Text = ((T $catKey).ToUpperInvariant()) + $(if ($mod.licence) { '  ·  ' + [string]$mod.licence } else { '' })
            $cat.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFB15C')
            $cat.FontFamily = 'Segoe UI'
            $cat.FontSize = 9.5
            $cat.FontWeight = 'Bold'
            [void]$body.Children.Add($cat)
            $name = New-Object System.Windows.Controls.TextBlock
            $name.Text = [string]$mod.name
            $name.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F2EFFA')
            $name.FontFamily = 'Segoe UI'
            $name.FontSize = 13
            $name.FontWeight = 'SemiBold'
            $name.TextWrapping = 'Wrap'
            $name.Margin = '0,3,0,0'
            [void]$body.Children.Add($name)
            $compatTb = New-Object System.Windows.Controls.TextBlock
            $compatTb.Text = if ($row.Compat) { (T 'mods.portwatchCompat') -f $buildName } else { (T 'mods.portwatchNoCompat') -f $buildName }
            $compatTb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString($(if ($row.Compat) { '#86EFAC' } else { '#FFB15C' }))
            $compatTb.FontFamily = 'Segoe UI'
            $compatTb.FontSize = 10
            $compatTb.Margin = '0,4,0,0'
            [void]$body.Children.Add($compatTb)
            $desc = New-Object System.Windows.Controls.TextBlock
            $sumText = ([string]$mod.summary -replace '\s+', ' ').Trim()
            if ($sumText.Length -gt 210) { $sumText = $sumText.Substring(0, 207) + '...' }
            $desc.Text = $sumText
            $desc.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
            $desc.FontFamily = 'Segoe UI'
            $desc.FontSize = 10.5
            $desc.TextWrapping = 'Wrap'
            $desc.Margin = '0,4,0,0'
            [void]$body.Children.Add($desc)
            $status = New-Object System.Windows.Controls.TextBlock
            $statusText = if ($inst) { (T 'mods.installed') -f $inst.version } else { (T 'mods.notInstalled') }
            if ($hasUpdate) { $statusText += ' - ' + ((T 'mods.updateAvailable') -f $latest) }
            if (-not $mod.installable -and -not $inst) { $statusText += ' - ' + (T 'mods.repoOnly') }
            $status.Text = $statusText
            $status.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString($(if ($hasUpdate) { '#FFB15C' } else { '#A9A4C4' }))
            $status.FontFamily = 'Segoe UI'
            $status.FontSize = 10
            $status.TextWrapping = 'Wrap'
            $status.Margin = '0,6,0,0'
            [void]$body.Children.Add($status)
            $buttons = New-Object System.Windows.Controls.WrapPanel
            $buttons.Margin = '0,8,0,0'
            if ($mod.installable -and (-not $inst -or $hasUpdate)) {
                $primary = New-Object System.Windows.Controls.Button
                $primary.Style = $win.FindResource('Btn')
                $primary.Content = if ($hasUpdate) { T 'mods.update' } else { T 'mods.install' }
                $primary.Height = 28
                $primary.FontSize = 11
                $primary.Margin = '0,0,6,6'
                $primary.Add_Click({ param($s, $e) Install-Mod $mod }.GetNewClosure())
                [void]$buttons.Children.Add($primary)
            }
            if ($mod.repoUrl) {
                $repoBtn = New-Object System.Windows.Controls.Button
                $repoBtn.Style = $win.FindResource('Btn')
                $repoBtn.Content = T 'mods.repo'
                $repoBtn.Height = 28
                $repoBtn.FontSize = 11
                $repoBtn.Margin = '0,0,6,6'
                $repoUrl = [string]$mod.repoUrl
                $repoBtn.Add_Click({ param($s, $e) Start-Process $repoUrl }.GetNewClosure())
                [void]$buttons.Children.Add($repoBtn)
            }
            [void]$body.Children.Add($buttons)
            [void]$sp.Children.Add($body)
            $card.Child = $sp
            [void]$pwWrap.Children.Add($card)
        }
    }
}

# ----- Spectre Menu + Speedometer (VISE Luau, available on every build) -----
function Get-BuildExeDir($b) {
    if (-not $b) { return '' }
    try {
        if (-not [string]$b.exe) { return '' }
        $exe = Get-ExePath $b
        if (-not $exe -or -not (Test-Path -LiteralPath $exe -PathType Leaf)) { return '' }
        return (Split-Path -Parent $exe)
    } catch { return '' }
}

function Test-BogdyBuild($b) {
    if (-not $b) { return $false }
    return ([string]$b.installer -eq 'bogdy' -or [string]$b.process -like 'victory-amd*')
}

function Test-ClancyBuild($b) {
    if (-not $b) { return $false }
    $s = (([string]$b.portwatchId) + ' ' + ([string]$b.portwatchRepo) + ' ' + ([string]$b.repoUrl) + ' ' + ([string]$b.updateRepo) + ' ' + ([string]$b.repo) + ' ' + ([string]$b.name) + ' ' + ([string]$b.process) + ' ' + ([string]$b.exe)).ToLowerInvariant()
    return ($s -match 'clancy')
}

function Get-ClancyRoot($b) {
    if (-not $b) { return '' }
    $exeDir = Get-BuildExeDir $b
    if ($exeDir) {
        if ((Split-Path -Leaf $exeDir) -ieq 'bin') { return (Split-Path -Parent $exeDir) }
        return $exeDir
    }
    $repo = Get-RepoPath $b
    if ($repo) { return $repo }
    return ''
}

function Ensure-ClancyDependencies($b) {
    $croot = Get-ClancyRoot $b
    if (-not $croot) { return $false }
    $binDir = Join-Path $croot 'bin'
    $d3dDir = Join-Path $binDir 'D3D12'
    $fsrDir = Join-Path $binDir 'fsr'
    $coreDll = Join-Path $d3dDir 'D3D12Core.dll'
    $layersDll = Join-Path $d3dDir 'd3d12SDKLayers.dll'
    if (-not (Test-Path -LiteralPath $coreDll) -or -not (Test-Path -LiteralPath $layersDll)) {
        New-Item -ItemType Directory -Force -Path $d3dDir | Out-Null
        # Reuse the Agility SDK already shipped by VODKA / LarpCity when signed.
        foreach ($srcDir in @((Join-Path $root 'run-vodka-rdna\D3D12'), (Join-Path $root 'run-larpcity\bin\D3D12'), (Join-Path $root 'run-vodka\D3D12'))) {
            foreach ($n in @('D3D12Core.dll', 'd3d12SDKLayers.dll')) {
                $dst = Join-Path $d3dDir $n
                if (Test-Path -LiteralPath $dst) { continue }
                $src = Join-Path $srcDir $n
                if (-not (Test-Path -LiteralPath $src)) { continue }
                try {
                    $sig = Get-AuthenticodeSignature -LiteralPath $src
                    if ($sig -and $sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match 'Microsoft') {
                        Copy-Item -LiteralPath $src -Destination $dst -Force
                    }
                } catch { }
            }
        }
        if (-not (Test-Path -LiteralPath $coreDll) -or -not (Test-Path -LiteralPath $layersDll)) {
            $cache = Join-Path $env:TEMP 'spectre-clancy-deps'
            New-Item -ItemType Directory -Force -Path $cache | Out-Null
            $nupkg = Join-Path $cache 'microsoft.direct3d.d3d12.1.620.2.nupkg'
            $pkgOk = $false
            if (Test-Path -LiteralPath $nupkg) {
                try {
                    Add-Type -AssemblyName System.IO.Compression.FileSystem
                    $z0 = [System.IO.Compression.ZipFile]::OpenRead($nupkg)
                    $pkgOk = (@($z0.Entries | Where-Object { $_.FullName -eq 'build/native/bin/x64/D3D12Core.dll' }).Count -gt 0)
                    $z0.Dispose()
                } catch { $pkgOk = $false }
            }
            if (-not $pkgOk) {
                if (Test-Path -LiteralPath $nupkg) { Remove-Item -LiteralPath $nupkg -Force -ErrorAction SilentlyContinue }
                Invoke-DownloadWithProgress 'https://api.nuget.org/v3-flatcontainer/microsoft.direct3d.d3d12/1.620.2/microsoft.direct3d.d3d12.1.620.2.nupkg' $nupkg 'DirectX 12 Agility SDK 1.620.2'
            }
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $z = [System.IO.Compression.ZipFile]::OpenRead($nupkg)
            try {
                foreach ($n in @('D3D12Core.dll', 'd3d12SDKLayers.dll')) {
                    $entry = $z.Entries | Where-Object { $_.FullName -eq ('build/native/bin/x64/' + $n) } | Select-Object -First 1
                    if (-not $entry) { continue }
                    $tmp = Join-Path $cache ('extract-' + $n)
                    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $tmp, $true)
                    try {
                        $sig = Get-AuthenticodeSignature -LiteralPath $tmp
                        if ($sig -and $sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match 'Microsoft') {
                            Copy-Item -LiteralPath $tmp -Destination (Join-Path $d3dDir $n) -Force
                        }
                    } finally {
                        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
                    }
                }
            } finally { $z.Dispose() }
        }
    }
    # FSR DLLs are optional for Clancy: reuse the signed ones already installed for VODKA/VODKA RDNA/LarpCity.
    if (-not (Test-Path -LiteralPath (Join-Path $fsrDir 'amd_fidelityfx_loader_dx12.dll')) -or -not (Test-Path -LiteralPath (Join-Path $fsrDir 'amd_fidelityfx_upscaler_dx12.dll'))) {
        $sources = @((Join-Path $root 'run-vodka-rdna\fsr'), (Join-Path $root 'run-vodka\fsr'), (Join-Path $root 'run-larpcity\bin\fsr'), (Join-Path $root 'run-larpcity\fsr'))
        $srcFound = $null
        foreach ($s in $sources) {
            if ((Test-Path -LiteralPath (Join-Path $s 'amd_fidelityfx_loader_dx12.dll')) -and (Test-Path -LiteralPath (Join-Path $s 'amd_fidelityfx_upscaler_dx12.dll'))) { $srcFound = $s; break }
        }
        if ($srcFound) {
            New-Item -ItemType Directory -Force -Path $fsrDir | Out-Null
            foreach ($n in @('amd_fidelityfx_loader_dx12.dll', 'amd_fidelityfx_upscaler_dx12.dll', 'amd_fidelityfx_framegeneration_dx12.dll', 'LICENSE.md')) {
                $src = Join-Path $srcFound $n
                $dst = Join-Path $fsrDir $n
                if ((Test-Path -LiteralPath $src) -and -not (Test-Path -LiteralPath $dst)) {
                    try {
                        $sig = Get-AuthenticodeSignature -LiteralPath $src
                        if ($n -eq 'LICENSE.md' -or ($sig -and $sig.Status -eq 'Valid')) { Copy-Item -LiteralPath $src -Destination $dst -Force }
                    } catch { }
                }
            }
        }
    }
    return (Test-Path -LiteralPath $coreDll)
}

function Test-ModMenuSupported($b) {
    if (-not $b) { return $false }
    $kind = (([string]$b.portwatchId) + ' ' + ([string]$b.name) + ' ' + ([string]$b.repo) + ' ' + ([string]$b.process) + ' ' + ([string]$b.exe)).ToLowerInvariant()
    # Kelvaroq/Coroq only load script hooks from their own Mods page, not an xinput proxy.
    if ($kind -match 'kelvaroq|coroq') { return $false }
    if (Test-ClancyBuild $b) { return $true }
    if ([string]$b.launchMode -in @('cmd', 'vodka', 'minixs')) { return $true }
    if ([string]$b.installer -in @('bogdy', 'larpamd', 'larpcity', 'vodka', 'minixs')) { return $true }
    if ($b.custom -or [string]$b.launchMode -eq 'exe') {
        try { return [bool]((Get-BuildExeDir $b) -ne '') } catch { return $false }
    }
    return $false
}

function Disable-BogdyBundledMods([string]$exeDir) {
    if (-not $exeDir) { return }
    $mods = Join-Path $exeDir 'mods'
    $dest = Join-Path $exeDir 'mods_disabled_external'
    foreach ($rel in @('BogdyMenu.asi', 'ViceHook.dll', 'BogdyMenu', '.victory-launcher-bogdy-menu.txt')) {
        $src = Join-Path $mods $rel
        if (-not (Test-Path -LiteralPath $src)) { continue }
        try {
            New-Item -ItemType Directory -Force -Path $dest | Out-Null
            $target = Join-Path $dest $rel
            if (Test-Path -LiteralPath $target) {
                $item = Get-Item -LiteralPath $target -Force
                if ($item.PSIsContainer) { Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue }
                else { Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue }
            }
            Move-Item -LiteralPath $src -Destination $target -Force
        } catch { }
    }
}

function Test-ViseInstalled($b) {
    if (-not $b) { return $false }
    if (Test-ClancyBuild $b) {
        $croot = Get-ClancyRoot $b
        if (-not $croot) { return $false }
        $viseDir = Join-Path $croot 'mods\vise'
        return ((Test-Path -LiteralPath (Join-Path $viseDir 'vise_core.dll')) -and (Test-Path -LiteralPath (Join-Path $viseDir 'plugins\vise-luau.asi')) -and (Test-Path -LiteralPath (Join-Path $viseDir 'profiles\1.0.2.1.json')))
    }
    $exeDir = Get-BuildExeDir $b
    if (-not $exeDir) { return $false }
    if (-not (Test-Path -LiteralPath (Join-Path $exeDir 'vise_core.dll'))) { return $false }
    if (-not (Test-Path -LiteralPath (Join-Path $exeDir 'plugins\vise-luau.asi'))) { return $false }
    $xinput = Join-Path $exeDir 'xinput1_4.dll'
    if (-not (Test-Path -LiteralPath $xinput)) { return $false }
    try {
        $got = (Get-FileHash -LiteralPath $xinput -Algorithm SHA256).Hash.ToLowerInvariant()
        $want = ''
        # Install-VISE writes the hashes of the files it installed here; it is refreshed by every upgrade, while the
        # vise-manage CLI manifest can stay stale after an installer-only upgrade (1.0.x).
        $installManifest = Join-Path $exeDir '.vise-install-manifest.json'
        if (Test-Path -LiteralPath $installManifest) {
            try {
                $im = Get-Content -LiteralPath $installManifest -Raw | ConvertFrom-Json
                if ($im -and $im.PSObject.Properties['file_hashes'] -and $im.file_hashes) {
                    foreach ($hp in @($im.file_hashes.PSObject.Properties)) {
                        if ($hp.Name -ieq 'xinput1_4.dll' -and $hp.Value) { $want = ([string]$hp.Value).ToLowerInvariant(); break }
                    }
                }
            } catch { }
        }
        if (-not $want) {
            $manifest = Join-Path $exeDir '.vise-manage-manifest.json'
            if (Test-Path -LiteralPath $manifest) {
                $doc = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
                foreach ($entry in @($doc.files)) {
                    if ([string]$entry.path -ieq 'xinput1_4.dll' -and [string]$entry.sha256) { $want = ([string]$entry.sha256).ToLowerInvariant(); break }
                }
            }
        }
        if ($want) { return ($got -eq $want) }
    } catch { }
    return $true
}

function Get-SpectreMenuScriptPath {
    return (Join-Path $root 'assets\mods\spectre_menu.luau')
}

function Get-SpectreEstatesScriptPath {
    return (Join-Path $root 'assets\mods\spectre_estates.luau')
}

function Get-SpectreCarsAssetDir {
    return (Join-Path $root 'assets\mods\spectre_cars')
}

function Get-SpectreScriptDir($b) {
    if (-not $b) { return '' }
    if (Test-ClancyBuild $b) {
        $croot = Get-ClancyRoot $b
        if ($croot) { return (Join-Path $croot 'mods\vise\scripts') }
        return ''
    }
    $exeDir = Get-BuildExeDir $b
    if (-not $exeDir) { return '' }
    return (Join-Path $exeDir 'scripts')
}

function Enable-ViseModMenuOverlay($exeDir) {
    if (-not $exeDir) { return }
    $ini = Join-Path $exeDir 'vise.ini'
    if (-not (Test-Path -LiteralPath $ini)) { return }
    try {
        $lines = New-Object System.Collections.ArrayList
        foreach ($line in @(Get-Content -LiteralPath $ini -ErrorAction Stop)) { [void]$lines.Add([string]$line) }
        $inVise = $false
        $hasSection = $false
        $hasKey = $false
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $line = [string]$lines[$i]
            if ($line -match '^\s*\[\s*([^\]]+?)\s*\]\s*$') {
                if ($inVise -and -not $hasKey) {
                    $lines.Insert($i, 'frame_gen_compat = off')
                    $hasKey = $true
                    break
                }
                $inVise = ($Matches[1].Trim().ToLowerInvariant() -eq 'vise')
                if ($inVise) { $hasSection = $true }
                continue
            }
            if ($inVise -and $line -match '^\s*frame_gen_compat\s*=') {
                $lines[$i] = 'frame_gen_compat = off'
                $hasKey = $true
            }
        }
        if (-not $hasKey -and $inVise) {
            [void]$lines.Add('frame_gen_compat = off')
            $hasKey = $true
        }
        if (-not $hasSection -and -not $hasKey) {
            [void]$lines.Add('[vise]')
            [void]$lines.Add('frame_gen_compat = off')
        }
        [IO.File]::WriteAllLines($ini, [string[]]$lines.ToArray([string]), (New-Object Text.UTF8Encoding($false)))
    } catch { }
}

function Get-ViseReleaseInfo {
    return (Get-ModReleaseInfo @{ repo = 'letilav0/VISE'; assetPattern = '^VISE-Runner-Bundle-.*-windows-x64\.zip$' })
}

function Get-ViseBundleRoot {
    param($Rel = $null)
    $rel = $Rel
    if (-not $rel) { $rel = Get-ViseReleaseInfo }
    if (-not $rel -or -not $rel.Tag -or -not $rel.Url) { throw 'release VISE non trovata' }
    $sha = [string]$rel.Sha256
    if (-not $sha) {
        $sumUrl = "https://github.com/letilav0/VISE/releases/download/$($rel.Tag)/SHA256SUMS.txt"
        $sumContent = (Invoke-WebRequest -Uri $sumUrl -UseBasicParsing -TimeoutSec 25).Content
        $sums = if ($sumContent -is [byte[]]) { [Text.Encoding]::UTF8.GetString($sumContent) } else { [string]$sumContent }
        foreach ($line in ($sums -split "`r?`n")) {
            if ($line -match '^([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$' -and $Matches[2] -ieq [string]$rel.Name) {
                $sha = $Matches[1]
                break
            }
        }
        if (-not $sha) { throw 'SHA-256 VISE non trovato nella release' }
    }
    $cache = Join-Path $env:TEMP ('spectre-vise-cache-' + [string]$rel.Tag)
    $zip = Join-Path $cache ([string]$rel.Name)
    $stage = Join-Path $cache 'bundle'
    New-Item -ItemType Directory -Force -Path $cache | Out-Null
    $haveZip = $false
    if (Test-Path -LiteralPath $zip) {
        try { $haveZip = ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant() -eq ([string]$sha).ToLowerInvariant()) } catch { }
    }
    if (-not $haveZip) {
        if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
        Invoke-DownloadWithProgress ([string]$rel.Url) $zip ([string]$rel.Name) $sha
    }
    $installer = $null
    if (Test-Path -LiteralPath $stage) {
        $installer = Get-ChildItem -LiteralPath $stage -Recurse -File -Filter 'Install-VISE.cmd' -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    if ($installer) {
        $bjson = Join-Path (Split-Path -Parent $installer.FullName) 'vise-bundle.json'
        $cachedVer = ''
        if (Test-Path -LiteralPath $bjson) { try { $cachedVer = [string]((Get-Content -LiteralPath $bjson -Raw | ConvertFrom-Json).version) } catch { } }
        $wantVer = ([string]$rel.Tag) -replace '^[vV]', ''
        if (-not $cachedVer -or ($wantVer -and $cachedVer -ne $wantVer)) { $installer = $null }
    }
    if (-not $installer) {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
        Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force
        $installer = Get-ChildItem -LiteralPath $stage -Recurse -File -Filter 'Install-VISE.cmd' -ErrorAction SilentlyContinue | Select-Object -First 1
    }
    if (-not $installer) { throw 'Install-VISE.cmd non trovato' }
    return (Split-Path -Parent $installer.FullName)
}

function Get-ViseInstallDir($b) {
    if (-not $b) { return '' }
    if (Test-ClancyBuild $b) {
        $croot = Get-ClancyRoot $b
        if ($croot) { return (Join-Path $croot 'mods\vise') }
        return ''
    }
    return (Get-BuildExeDir $b)
}

function Get-ViseInstalledVersion($b) {
    $dir = Get-ViseInstallDir $b
    if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { return '' }
    $bj = Join-Path $dir 'vise-bundle.json'
    if (Test-Path -LiteralPath $bj) {
        try {
            $doc = Get-Content -LiteralPath $bj -Raw | ConvertFrom-Json
            if ($doc -and $doc.PSObject.Properties['version'] -and $doc.version) { return ([string]$doc.version -replace '^[vV]', '') }
        } catch { }
    }
    $mf = Join-Path $dir '.vise-install-manifest.json'
    if (Test-Path -LiteralPath $mf) {
        try {
            $doc = Get-Content -LiteralPath $mf -Raw | ConvertFrom-Json
            foreach ($k in @('version', 'bundle_version', 'vise_version')) {
                if ($doc.PSObject.Properties[$k] -and $doc.$k) { return ([string]$doc.$k -replace '^[vV]', '') }
            }
        } catch { }
    }
    $log = Join-Path $dir 'vise.log'
    if (Test-Path -LiteralPath $log) {
        try {
            $first = Get-Content -LiteralPath $log -TotalCount 3 -ErrorAction SilentlyContinue | Where-Object { $_ -match 'version=([0-9][0-9A-Za-z.\-]*)' } | Select-Object -First 1
            if ($first -and $first -match 'version=([0-9][0-9A-Za-z.\-]*)') { return $Matches[1] }
        } catch { }
    }
    return ''
}

function Get-ViseLatestInfo {
    param([switch]$Force)
    if (-not $Force -and $script:viseLatestInfo -and ((Get-Date) - $script:viseLatestCheckedAt).TotalMinutes -lt 10) { return $script:viseLatestInfo }
    $info = $null
    $errMsg = ''
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $headers = @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/vnd.github+json' }
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/letilav0/VISE/releases/latest' -Headers $headers -TimeoutSec 8
        $asset = @($rel.assets | Where-Object { [string]$_.name -match '^VISE-Runner-Bundle-.*-windows-x64\.zip$' }) | Select-Object -First 1
        if (-not $asset) { throw 'asset VISE Runner Bundle non trovato' }
        $sumUrl = "https://github.com/letilav0/VISE/releases/download/$($rel.tag_name)/SHA256SUMS.txt"
        $sumContent = (Invoke-WebRequest -Uri $sumUrl -UseBasicParsing -TimeoutSec 10).Content
        $sums = if ($sumContent -is [byte[]]) { [Text.Encoding]::UTF8.GetString($sumContent) } else { [string]$sumContent }
        $sha = ''
        foreach ($line in ($sums -split "`r?`n")) {
            if ($line -match '^([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$' -and $Matches[2] -ieq [string]$asset.name) { $sha = $Matches[1]; break }
        }
        $info = [pscustomobject]@{ Version = (([string]$rel.tag_name) -replace '^[vV]', ''); Tag = [string]$rel.tag_name; Name = [string]$asset.name; Url = [string]$asset.browser_download_url; Sha256 = $sha; Error = '' }
    } catch {
        $errMsg = $_.Exception.Message
        # Fallback: redirect-based latest tag (works even if the GitHub API is rate-limited or blocked).
        try {
            $tag = Get-ModLatestTag 'letilav0/VISE' 'github.com'
            if ($tag) {
                $ver = $tag -replace '^[vV]', ''
                $info = [pscustomobject]@{ Version = $ver; Tag = $tag; Name = "VISE-Runner-Bundle-$ver-windows-x64.zip"; Url = "https://github.com/letilav0/VISE/releases/download/$tag/VISE-Runner-Bundle-$ver-windows-x64.zip"; Sha256 = ''; Error = '' }
            }
        } catch { }
        if (-not $info) { $info = [pscustomobject]@{ Version = ''; Tag = ''; Name = ''; Url = ''; Sha256 = ''; Error = $errMsg } }
    }
    $script:viseLatestInfo = $info
    $script:viseLatestCheckedAt = Get-Date
    return $info
}

function Set-ViseStandardLayout([string]$exeDir, [bool]$bogdy) {
    if (-not $exeDir) { return }
    $disabled = Join-Path $exeDir 'plugins\.disabled'
    New-Item -ItemType Directory -Force -Path $disabled | Out-Null
    foreach ($name in @('vise-mnk.asi', 'vise-vfs.asi', 'vise-console.asi', 'hello.asi')) {
        $plugin = Join-Path $exeDir ('plugins\' + $name)
        if (Test-Path -LiteralPath $plugin) {
            $dest = Join-Path $disabled $name
            if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue }
            Move-Item -LiteralPath $plugin -Destination $dest -Force
        }
    }
    foreach ($n in @('ViceHook.dll', 'ViceHook.ini')) {
        $src = Join-Path $exeDir $n
        if (Test-Path -LiteralPath $src) {
            $dest = Join-Path $exeDir ($n + '.spectre-disabled')
            if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue }
            Move-Item -LiteralPath $src -Destination $dest -Force
        }
    }
    if ($bogdy) { Disable-BogdyBundledMods $exeDir }
}

function Update-ViseRuntimeIfNeeded($b, [bool]$Notify = $true) {
    if (-not $b) { return $false }
    if ($script:viseUpdating) { return $false }
    if (-not (Test-ModMenuSupported $b)) { return $false }
    if (-not (Get-BuildExeDir $b)) { return $false }
    if (-not (Test-ViseInstalled $b)) { return $false }
    $cur = Get-ViseInstalledVersion $b
    $latest = Get-ViseLatestInfo
    if (-not $latest -or -not $latest.Version) { return $false }
    if ($cur -and -not (Test-NewerVersion ([string]$latest.Version) $cur)) { return $true }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { return $false }
    $script:viseUpdating = $true
    $ok = $false
    try {
        $fromLabel = if ($cur) { $cur } else { '?' }
        Add-Log ("VISE update " + $b.name + ": " + $fromLabel + " -> " + [string]$latest.Version)
        try { Add-LogT 'log.viseUpdating' @($b.name, $fromLabel, [string]$latest.Version) } catch { }
        $bundle = Get-ViseBundleRoot $latest
        if (Test-ClancyBuild $b) {
            $ok = [bool](Install-ViseForClancy $b $bundle)
        } else {
            $exeDir = Get-BuildExeDir $b
            $bogdy = Test-BogdyBuild $b
            if ($bogdy) { Disable-BogdyBundledMods $exeDir }
            $installer = Join-Path $bundle 'Install-VISE.cmd'
            if (-not (Test-Path -LiteralPath $installer)) { throw 'Install-VISE.cmd non trovato' }
            $arg = '/c ""' + $installer + '" /install "' + $exeDir + '" --no-trainer'
            if ($bogdy) { $arg += ' -DisableExternalViceHook' }
            $arg += '"'
            $proc = Start-Process -FilePath 'cmd.exe' -ArgumentList $arg -WorkingDirectory $bundle -WindowStyle Hidden -Wait -PassThru
            $ok = Test-ViseInstalled $b
            if (-not $ok) { throw ('Install-VISE exit ' + $proc.ExitCode) }
            Set-ViseStandardLayout $exeDir $bogdy
        }
        if ($ok) {
            $overlayDir = if (Test-ClancyBuild $b) { Join-Path (Get-ClancyRoot $b) 'mods\vise' } else { Get-BuildExeDir $b }
            Enable-ViseModMenuOverlay $overlayDir
            # Re-apply the Spectre scripts (VISE upgrades keep user scripts, but make sure the menu state is current).
            $wantMenu = ($script:cfg.modMenuEnabled -eq $true)
            try { Deploy-SpectreMenuFiles $b $wantMenu } catch { }
            $newVer = Get-ViseInstalledVersion $b
            $newLabel = if ($newVer) { $newVer } else { [string]$latest.Version }
            Add-Log ("VISE updated for " + $b.name + ": " + $fromLabel + " -> " + $newLabel)
            try { Add-LogT 'log.viseUpdated' @($b.name, $fromLabel, $newLabel) } catch { }
            if ($Notify) {
                try { Show-Notification (T 'app.title') ((T 'msg.viseUpdated') -f $b.name, $fromLabel, $newLabel) 'success' 7 } catch { }
            }
        }
    } catch {
        Add-Log ("VISE update failed for " + $b.name + ": " + $_.Exception.Message)
        try { Add-LogT 'log.viseUpdateFail' @($b.name, $_.Exception.Message) } catch { }
        $ok = $false
    } finally { $script:viseUpdating = $false }
    return $ok
}

function Invoke-ViseAutoUpdateInstalled($latest) {
    if (-not $latest -or -not $latest.Version) { return 0 }
    if ($script:viseUpdating) { return 0 }
    $updated = @()
    $targets = @()
    foreach ($bp in @($script:cfg.builds.PSObject.Properties)) {
        $bb = $bp.Value
        if (-not $bb) { continue }
        try {
            if (-not (Test-ModMenuSupported $bb)) { continue }
            if (-not (Test-ViseInstalled $bb)) { continue }
        } catch { continue }
        $cur = ''
        try { $cur = Get-ViseInstalledVersion $bb } catch { }
        if ($cur -and -not (Test-NewerVersion ([string]$latest.Version) $cur)) { continue }
        $targets += $bb
    }
    foreach ($bb in $targets) {
        if (Get-Process -Name $bb.process -ErrorAction SilentlyContinue) { continue }
        try {
            if (Update-ViseRuntimeIfNeeded $bb $false) { $updated += [string]$bb.name }
        } catch { }
    }
    if ($updated.Count -gt 0) {
        $names = ($updated -join ', ')
        Add-Log ("VISE auto-updated to " + [string]$latest.Version + ": " + $names)
        if ($script:viseNotifiedVersion -ne ([string]$latest.Version + '|' + $names)) {
            $script:viseNotifiedVersion = ([string]$latest.Version + '|' + $names)
            try { Show-Notification (T 'app.title') ((T 'msg.viseAutoUpdated') -f [string]$latest.Version, $names) 'success' 8 } catch { }
        }
        try { Update-ModMenuState } catch { }
        try { Update-Status } catch { }
    }
    return $updated.Count
}

function Start-ViseAutoUpdateCheck {
    if ($script:viseAutoJob -or $script:viseUpdating) { return }
    try {
        $script:viseAutoJob = Start-Job -ScriptBlock {
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                $headers = @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/vnd.github+json' }
                $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/letilav0/VISE/releases/latest' -Headers $headers -TimeoutSec 15
                $asset = @($rel.assets | Where-Object { [string]$_.name -match '^VISE-Runner-Bundle-.*-windows-x64\.zip$' }) | Select-Object -First 1
                if (-not $asset) { throw 'asset VISE Runner Bundle non trovato' }
                $sum = (Invoke-WebRequest -Uri "https://github.com/letilav0/VISE/releases/download/$($rel.tag_name)/SHA256SUMS.txt" -UseBasicParsing -TimeoutSec 15).Content
                if ($sum -is [byte[]]) { $sum = [Text.Encoding]::UTF8.GetString($sum) }
                $sha = ''
                foreach ($line in ([string]$sum -split "`r?`n")) {
                    if ($line -match '^([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$' -and $Matches[2] -ieq [string]$asset.name) { $sha = $Matches[1]; break }
                }
                [pscustomobject]@{ Version = (([string]$rel.tag_name) -replace '^[vV]', ''); Tag = [string]$rel.tag_name; Name = [string]$asset.name; Url = [string]$asset.browser_download_url; Sha256 = $sha; Error = '' }
            } catch {
                $errMsg = $_.Exception.Message
                # Fallback without the GitHub API (works when the API rate limit is exhausted).
                try {
                    $tag = ''
                    $req = [Net.HttpWebRequest]::Create('https://github.com/letilav0/VISE/releases/latest')
                    $req.AllowAutoRedirect = $false
                    $req.UserAgent = 'SpectreLauncherVI'
                    $req.Timeout = 8000
                    $resp = $req.GetResponse()
                    $loc = [string]$resp.Headers['Location']
                    $resp.Close()
                    if ($loc -match '/tag/([^/?#]+)') { $tag = [Uri]::UnescapeDataString($Matches[1]) }
                    if ($tag) {
                        $ver = $tag -replace '^[vV]', ''
                        $assetName = "VISE-Runner-Bundle-$ver-windows-x64.zip"
                        $assetUrl = "https://github.com/letilav0/VISE/releases/download/$tag/$assetName"
                        $sha = ''
                        try {
                            $sum = (Invoke-WebRequest -Uri "https://github.com/letilav0/VISE/releases/download/$tag/SHA256SUMS.txt" -UseBasicParsing -TimeoutSec 12).Content
                            if ($sum -is [byte[]]) { $sum = [Text.Encoding]::UTF8.GetString($sum) }
                            foreach ($line in ([string]$sum -split "`r?`n")) {
                                if ($line -match '^([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$' -and $Matches[2] -ieq $assetName) { $sha = $Matches[1]; break }
                            }
                        } catch { }
                        return [pscustomobject]@{ Version = $ver; Tag = $tag; Name = $assetName; Url = $assetUrl; Sha256 = $sha; Error = '' }
                    }
                } catch { }
                [pscustomobject]@{ Version = ''; Tag = ''; Name = ''; Url = ''; Sha256 = ''; Error = $errMsg }
            }
        }
        $script:viseAutoTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:viseAutoTimer.Interval = [TimeSpan]::FromSeconds(1)
        $script:viseAutoTimer.Add_Tick({
            $script:lastTimer = 'viseAuto'
            $job = $script:viseAutoJob
            if (-not $job) { if ($script:viseAutoTimer) { $script:viseAutoTimer.Stop() }; return }
            if ($job.State -notin @('Completed', 'Failed')) { return }
            $res = $null
            try { $res = @($job | Receive-Job -ErrorAction SilentlyContinue) | Select-Object -First 1 } catch { }
            Remove-Job $job -Force -ErrorAction SilentlyContinue
            $script:viseAutoJob = $null
            if ($script:viseAutoTimer) { $script:viseAutoTimer.Stop(); $script:viseAutoTimer = $null }
            $script:viseLatestInfo = $res
            $script:viseLatestCheckedAt = Get-Date
            if (-not $res -or $res.Error) {
                if ($res -and $res.Error) { Add-Log ('VISE auto-update check: ' + $res.Error) }
                return
            }
            try { [void](Invoke-ViseAutoUpdateInstalled $res) } catch { Add-Log ('VISE auto-update: ' + $_.Exception.Message) }
        })
        $script:viseAutoTimer.Start()
    } catch {
        Add-Log ('VISE auto-update: ' + $_.Exception.Message)
        $script:viseAutoJob = $null
    }
}

function Write-ViseConfigForClancy([string]$viseDir) {
    $ini = Join-Path $viseDir 'vise.ini'
    if (-not (Test-Path -LiteralPath $ini)) {
        $content = @(
            '[vise]',
            'tick_hz = 60',
            'game_tick = frame',
            'log_level = info',
            'enable_luau_watch = true',
            'enable_overlay = true',
            'frame_gen_compat = off',
            'hide_cursor = false',
            'auto_skip_intro = false',
            '',
            '[luau]',
            'max_scripts = 64'
        ) -join "`r`n"
        [IO.File]::WriteAllText($ini, $content + "`r`n", (New-Object Text.UTF8Encoding($false)))
    } else {
        Enable-ViseModMenuOverlay $viseDir
    }
}

function Install-ViseForClancy($b, [string]$bundle = '') {
    $croot = Get-ClancyRoot $b
    if (-not $croot) { throw 'Cartella Clancy non trovata' }
    $viseDir = Join-Path $croot 'mods\vise'
    if (-not $bundle) {
        if (Test-ViseInstalled $b) { return $true }
        $bundle = Get-ViseBundleRoot
    }
    $pluginsSrc = Join-Path $bundle 'plugins'
    $scriptsSrc = Join-Path $bundle 'scripts'
    $profilesSrc = Join-Path $bundle 'profiles'
    New-Item -ItemType Directory -Force -Path $viseDir, (Join-Path $viseDir 'plugins'), (Join-Path $viseDir 'scripts'), (Join-Path $viseDir 'profiles') | Out-Null
    Copy-Item -LiteralPath (Join-Path $bundle 'vise_core.dll') -Destination (Join-Path $viseDir 'vise_core.dll') -Force
    foreach ($opt in @('ViceHook.dll', 'vise-bundle.json')) {
        $src = Join-Path $bundle $opt
        if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $viseDir $opt) -Force }
    }
    foreach ($plugin in @('vise-luau.asi', 'vise-textures.asi')) {
        $src = Join-Path $pluginsSrc $plugin
        if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $viseDir ('plugins\' + $plugin)) -Force }
    }
    if (Test-Path -LiteralPath $profilesSrc) {
        Copy-Item -Path (Join-Path $profilesSrc '*') -Destination (Join-Path $viseDir 'profiles') -Recurse -Force
    }
    if (Test-Path -LiteralPath $scriptsSrc) {
        Copy-Item -Path (Join-Path $scriptsSrc '*') -Destination (Join-Path $viseDir 'scripts') -Recurse -Force
    }
    Write-ViseConfigForClancy $viseDir
    return (Test-ViseInstalled $b)
}

function Install-ViseRuntime($b) {
    if (Test-ClancyBuild $b) { return (Install-ViseForClancy $b) }
    $exeDir = Get-BuildExeDir $b
    if (-not $exeDir) { throw 'Cartella runner non trovata' }
    $bogdy = Test-BogdyBuild $b
    if ($bogdy) { Disable-BogdyBundledMods $exeDir }
    if (Test-ViseInstalled $b) { return $true }
    $bundle = Get-ViseBundleRoot
    $installer = Join-Path $bundle 'Install-VISE.cmd'
    if (-not (Test-Path -LiteralPath $installer)) { throw 'Install-VISE.cmd non trovato' }
    $arg = '/c ""' + $installer + '" /install "' + $exeDir + '" --no-trainer'
    if ($bogdy) { $arg += ' -DisableExternalViceHook' }
    $arg += '"'
    $proc = Start-Process -FilePath 'cmd.exe' -ArgumentList $arg -WorkingDirectory $bundle -WindowStyle Hidden -Wait -PassThru
    if (-not (Test-ViseInstalled $b)) { throw ('Install-VISE exit ' + $proc.ExitCode) }
    Set-ViseStandardLayout $exeDir $bogdy
    return $true
}

function Write-SpectreMenuScript([string]$dest, [bool]$menuOn) {
    $src = Get-SpectreMenuScriptPath
    if (-not (Test-Path -LiteralPath $src)) { throw 'assets\mods\spectre_menu.luau mancante' }
    $text = [IO.File]::ReadAllText($src)
    if (-not $menuOn) {
        $text = $text.Replace('local MENU_HOTKEY_ENABLED = true', 'local MENU_HOTKEY_ENABLED = false')
    }
    [IO.File]::WriteAllText($dest, $text, (New-Object Text.UTF8Encoding($false)))
}

function Test-SpectreMenuScriptState([string]$dest, [bool]$menuOn) {
    if (-not $dest -or -not (Test-Path -LiteralPath $dest)) { return $false }
    try {
        $text = [IO.File]::ReadAllText($dest)
        $off = $text.Contains('local MENU_HOTKEY_ENABLED = false')
        return ($off -eq (-not $menuOn))
    } catch { return $false }
}

function Remove-SpectreMenuFiles($b) {
    $scriptDir = Get-SpectreScriptDir $b
    if (-not $scriptDir) { return }
    foreach ($name in @('spectre_menu.luau', 'spectre_estates.luau')) {
        $p = Join-Path $scriptDir $name
        if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
    }
    $cars = Join-Path $scriptDir 'spectre_cars'
    if (Test-Path -LiteralPath $cars) { Remove-Item -LiteralPath $cars -Recurse -Force -ErrorAction SilentlyContinue }
    $speed = Join-Path $scriptDir '.data\spectre_menu.json'
    if (Test-Path -LiteralPath $speed) { Remove-Item -LiteralPath $speed -Force -ErrorAction SilentlyContinue }
}

function Deploy-SpectreMenuFiles($b, [bool]$menuOn) {
    $exeDir = Get-BuildExeDir $b
    if (-not $exeDir) { throw 'Cartella runner non trovata' }
    $scriptDir = Get-SpectreScriptDir $b
    if (-not $scriptDir) { throw 'Cartella script VISE non trovata' }
    New-Item -ItemType Directory -Force -Path $scriptDir | Out-Null
    Write-SpectreMenuScript (Join-Path $scriptDir 'spectre_menu.luau') $menuOn
    $srcCars = Get-SpectreCarsAssetDir
    if (Test-Path -LiteralPath $srcCars -PathType Container) {
        $carsDest = Join-Path $scriptDir 'spectre_cars'
        $srcCarCount = @(Get-ChildItem -LiteralPath $srcCars -File -Filter '*.jpg' -ErrorAction SilentlyContinue).Count
        $liveCarCount = if (Test-Path -LiteralPath $carsDest) { @(Get-ChildItem -LiteralPath $carsDest -File -Filter '*.jpg' -ErrorAction SilentlyContinue).Count } else { 0 }
        if (-not (Test-Path -LiteralPath $carsDest) -or ($srcCarCount -gt 0 -and $liveCarCount -lt $srcCarCount)) {
            New-Item -ItemType Directory -Force -Path $carsDest | Out-Null
            Copy-Item -Path (Join-Path $srcCars '*') -Destination $carsDest -Recurse -Force
        }
    }
    $estatesDest = Join-Path $scriptDir 'spectre_estates.luau'
    if ($script:cfg.estatesModEnabled -eq $true) {
        $srcEstates = Get-SpectreEstatesScriptPath
        if (Test-Path -LiteralPath $srcEstates) { Copy-Item -LiteralPath $srcEstates -Destination $estatesDest -Force }
    } elseif (Test-Path -LiteralPath $estatesDest) {
        Remove-Item -LiteralPath $estatesDest -Force -ErrorAction SilentlyContinue
    }
    $overlayDir = if (Test-ClancyBuild $b) { Join-Path (Get-ClancyRoot $b) 'mods\vise' } else { $exeDir }
    Enable-ViseModMenuOverlay $overlayDir
}

function Ensure-SpectreStack($b, [bool]$allowInstall = $true, [bool]$allowViseUpdate = $true) {
    if (-not $b) { return $false }
    $wantMenu = ($script:cfg.modMenuEnabled -eq $true)
    $wantSpeed = ($script:cfg.speedometerEnabled -ne $false)
    if (-not $wantMenu -and -not $wantSpeed) {
        Remove-SpectreMenuFiles $b
        return $false
    }
    if (-not (Test-ModMenuSupported $b)) { return $false }
    $exeDir = Get-BuildExeDir $b
    if (-not $exeDir) { return $false }
    if (-not (Test-ViseInstalled $b)) {
        if (-not $allowInstall) { return $false }
        $null = Install-ViseRuntime $b
    } elseif ($allowInstall -and $allowViseUpdate) {
        try { $null = Update-ViseRuntimeIfNeeded $b } catch { }
    }
    # Self-heal the standard layout (extra plugins disabled, ViceHook moved aside) on every pass; idempotent.
    if ($allowInstall -and -not (Test-ClancyBuild $b)) {
        try { Set-ViseStandardLayout $exeDir (Test-BogdyBuild $b) } catch { }
    }
    Deploy-SpectreMenuFiles $b $wantMenu
    return $true
}

function Set-ModMenuEnabled($b, [bool]$enable) {
    if (-not $b) { return }
    if ($enable -and -not (Test-ModMenuSupported $b)) {
        Show-Notification (T 'app.title') (T 'settings.modMenuNoBuild') 'warning' 8
        Update-ModMenuState
        return
    }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        Show-Notification (T 'app.title') (T 'settings.modMenuGame') 'warning' 8
        Update-ModMenuState
        return
    }
    if ($enable -and -not (Get-BuildExeDir $b)) {
        Show-Notification (T 'app.title') ((T 'msg.exeMissing') -f $b.name) 'warning' 8
        Update-ModMenuState
        return
    }
    if ($ui.ChkModMenu) { $ui.ChkModMenu.IsEnabled = $false }
    if ($ui.TxtModMenuStatus) { $ui.TxtModMenuStatus.Text = (T 'settings.modMenuBusy') }
    try {
        $script:cfg | Add-Member -NotePropertyName modMenuEnabled -NotePropertyValue ([bool]$enable) -Force
        foreach ($p in @($script:cfg.builds.PSObject.Properties)) {
            if ($p.Value.PSObject.Properties['modMenu']) { $p.Value.modMenu = $false }
        }
        Save-Config
        $done = 0
        $failures = @()
        foreach ($p in @($script:cfg.builds.PSObject.Properties)) {
            $bb = $p.Value
            if (-not (Test-ModMenuSupported $bb)) { continue }
            if (-not (Get-BuildExeDir $bb)) { continue }
            try {
                $ok = Ensure-SpectreStack $bb $true
                if ($ok -or (-not $enable)) { $done++ }
            } catch { $failures += ($bb.name + ': ' + $_.Exception.Message) }
        }
        if ($enable -and $done -eq 0 -and $failures.Count -gt 0) { throw $failures[0] }
        if ($enable) {
            Show-Notification (T 'app.title') (T 'settings.modMenuOn') 'success' 8
        } else {
            Show-Notification (T 'app.title') (T 'settings.modMenuOff') 'info' 8
        }
    } catch {
        Show-Notification (T 'app.title') ((T 'settings.modMenuFail') -f $_.Exception.Message) 'error' 10
    } finally {
        if ($ui.ChkModMenu) { $ui.ChkModMenu.IsEnabled = $true }
        Update-ModMenuState
    }
}

function Update-ModMenuState {
    if (-not $ui.ChkModMenu) { return }
    $b = Get-Build
    if (-not $b) {
        $ui.ChkModMenu.IsChecked = $false
        $ui.ChkModMenu.IsEnabled = $false
        if ($ui.TxtModMenuStatus) { $ui.TxtModMenuStatus.Text = '' }
        return
    }
    $supported = Test-ModMenuSupported $b
    $enabled = ($script:cfg.modMenuEnabled -eq $true)
    $ui.ChkModMenu.IsEnabled = $supported
    $ui.ChkModMenu.IsChecked = ($enabled -and $supported)
    if ($ui.TxtModMenuStatus) {
        if (-not $supported) {
            $ui.TxtModMenuStatus.Text = (T 'settings.modMenuNoBuild')
        } elseif ($enabled) {
            $scriptDir = Get-SpectreScriptDir $b
            $menuDest = if ($scriptDir) { Join-Path $scriptDir 'spectre_menu.luau' } else { '' }
            $estatesDest = if ($scriptDir) { Join-Path $scriptDir 'spectre_estates.luau' } else { '' }
            $menuOk = (Test-ViseInstalled $b) -and (Test-SpectreMenuScriptState $menuDest $true)
            if ($script:cfg.estatesModEnabled -eq $true) { $menuOk = $menuOk -and (Test-Path -LiteralPath $estatesDest) }
            $ui.TxtModMenuStatus.Text = if ($menuOk) { (T 'settings.modMenuOn') } else { (T 'settings.modMenuPending') }
        } else {
            $ui.TxtModMenuStatus.Text = (T 'settings.modMenuOff')
        }
    }
}

function Repair-ModMenuIfNeeded($b, [switch]$SkipViseUpdate) {
    if (-not $b) { return }
    $wantMenu = ($script:cfg.modMenuEnabled -eq $true)
    $wantSpeed = ($script:cfg.speedometerEnabled -ne $false)
    if (-not $wantMenu -and -not $wantSpeed) { return }
    if (-not (Test-ModMenuSupported $b)) { return }
    $exeDir = Get-BuildExeDir $b
    if (-not $exeDir) { return }
    $scriptDir = Get-SpectreScriptDir $b
    if (-not $scriptDir) { return }
    $hadVise = Test-ViseInstalled $b
    $scriptFile = Join-Path $scriptDir 'spectre_menu.luau'
    $hadState = Test-SpectreMenuScriptState $scriptFile $wantMenu
    $ok = $false
    try { $ok = Ensure-SpectreStack $b $true (-not $SkipViseUpdate) } catch { $ok = $false }
    if ($ok -and (-not $hadVise -or -not $hadState)) {
        try { Add-LogT 'log.modMenuRepaired' @($b.name) } catch { }
        try { Update-ModMenuState } catch { }
    }
}

function Get-CacheMB($b) {    $homePath = Get-HomePath $b
    if (-not $homePath -or -not (Test-Path -LiteralPath $homePath)) { return 0 }
    $cache = Join-Path $homePath $b.cache
    if (-not (Test-Path -LiteralPath $cache)) { return 0 }
    $key = $cache.ToLowerInvariant()
    if ($script:cacheSizeCache.ContainsKey($key)) { return $script:cacheSizeCache[$key].MB }
    $sum = (Get-ChildItem -LiteralPath $cache -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    if (-not $sum) { $sum = 0 }
    $mb = [math]::Round($sum / 1MB, 0)
    $script:cacheSizeCache[$key] = @{ MB = $mb; At = [DateTime]::UtcNow }
    return $mb
}
function Get-BackupText($b) {
    $homePath = Get-HomePath $b
    if (-not $homePath) { return '-' }
    $bk = Join-Path $homePath 'backups'
    if (-not (Test-Path -LiteralPath $bk)) { return '-' }
    $last = Get-ChildItem -LiteralPath $bk -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($last) { return $last.LastWriteTime.ToString('dd/MM HH:mm') }
    return '-'
}
function Get-PagingStatus {
    try {
        $pf = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' -Name PagingFiles -ErrorAction Stop).PagingFiles
        if ($pf) { return ($pf -join ' | ') }
    } catch { }
    return (T 'status.pagingSystem')
}
function Test-Runtime($b) {
    if ($b.launchMode -in @('minixs', 'vodka')) { return (Test-Path -LiteralPath (Get-ExePath $b)) }
    if ($b.launchMode -ne 'cmd') { return $true }
    $rt = Get-RuntimePath $b
    if (-not $rt) { return $false }
    if (Test-Path -LiteralPath (Join-Path $rt 'bin\launch.ps1')) { return $true }
    return (Test-Path -LiteralPath (Join-Path $rt $b.launchScript))
}

function Update-Status {
    $b = Get-Build
    if (-not $b) {
        if ($ui.TxtBuildName) { $ui.TxtBuildName.Text = T 'msg.noBuildsStatus' }
        if ($ui.TxtBuildState) { $ui.TxtBuildState.Text = T 'msg.noBuildsAvailable' }
        if ($ui.TxtGame) { $ui.TxtGame.Text = '' }
        if ($ui.TxtHomeBuild) { $ui.TxtHomeBuild.Text = T 'msg.noBuildsAvailable' }
        if ($ui.TxtHomeGame) { $ui.TxtHomeGame.Text = '' }
        if ($ui.TxtHomeCache) { $ui.TxtHomeCache.Text = '' }
        if ($ui.TxtHomeBackup) { $ui.TxtHomeBackup.Text = '' }
        if ($ui.BtnPlay) { $ui.BtnPlay.IsEnabled = $false }
        if ($ui.BtnClose) { $ui.BtnClose.IsEnabled = $false }
        return
    }
    $ver = Get-BuildVersion $b
    $commit = Get-BuildCommit $b
    $exe = Get-ExePath $b
    $stamp = if (Test-Path -LiteralPath $exe) { (Get-Item -LiteralPath $exe).LastWriteTime.ToString('dd/MM HH:mm') } else { (T 'status.missing') }
    $running = [bool](Get-Process -Name $b.process -ErrorAction SilentlyContinue)
    $cache = Get-CacheMB $b
    $backup = Get-BackupText $b
    $gameState = if ($running) { T 'status.open' } else { T 'status.closed' }
    $runtimeText = ''
    if ($b.launchMode -in @('cmd', 'minixs', 'vodka')) { $runtimeText = if (Test-Runtime $b) { T 'status.runtimeReady' } else { T 'status.runtimeMissing' } }
    $updatesOff = [bool]($b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled)

    $ui.TxtBuildName.Text = "$(T 'status.build'): $($b.name)"
    $ui.TxtBuildState.Text = "v$ver - src $commit`n$(T 'details.exe') $stamp"
    if ($runtimeText) { $ui.TxtBuildState.Text += "`n$runtimeText" }
    if ($updatesOff) { $ui.TxtBuildState.Text += "`n" + (T 'status.updatesDisabled') }
    $ui.TxtGame.Text = "$(T 'status.game'): $gameState"
    $ui.TxtGame.Foreground = if ($running) { [System.Windows.Media.Brushes]::LightGreen } else { [System.Windows.Media.Brushes]::Gainsboro }
    $ui.TxtVersion.Text = "Launcher v$($script:cfg.launcherVersion) - $($script:lang.ToUpper())"

    $ui.TxtHomeBuild.Text = "$(T 'home.buildLabel'): $($b.name)  |  v$ver  |  src $commit"
    $ui.TxtHomeGame.Text = "$(T 'home.gameLabel'): $gameState"
    $ui.TxtHomeCache.Text = "$(T 'home.cacheLabel'): $cache MB"
    $ui.TxtHomeBackup.Text = "$(T 'home.backupLabel'): $backup"

    $details = "$(T 'details.repo'): $((Get-RepoPath $b))`n$(T 'details.exe'): $exe`n$(T 'details.commit'): $commit`n$(T 'details.buildInfo'): $(Get-BuildInfoPath $b)"
    if ($b.launchMode -in @('cmd', 'minixs', 'vodka')) { $details += "`n$(T 'details.runtime'): $(Get-RuntimePath $b) ($runtimeText)" }
    $ui.TxtBuildDetails.Text = $details
    $ui.TxtLauncherVersion.Text = "Launcher v$($script:cfg.launcherVersion)`n$(T 'details.config'): $configPath"
    $ui.TxtLauncherUpdateStatus.Text = if ($script:cfg.launcherUpdateUrl) { "$(T 'details.manifest'): $($script:cfg.launcherUpdateUrl)" } else { T 'msg.launcherNoUrl' }
    $ui.TxtPagingStatus.Text = Get-PagingStatus
    $ui.TxtGamePath.Text = [string]$script:cfg.gameDir
    if ($ui.TxtBcpackPath) { $ui.TxtBcpackPath.Text = [string]$script:cfg.bcpackPath }
    if ($ui.ChkTelemetry) { $ui.ChkTelemetry.IsChecked = ($script:cfg.telemetryEnabled -ne $false) }
    if ($ui.CmbTelemetryPos -and $ui.CmbTelemetryPos.Items.Count -ge 6) {
        $posList = @('top-center', 'top-left', 'top-right', 'bottom-center', 'bottom-left', 'bottom-right')
        $pi = [Array]::IndexOf($posList, [string]$script:cfg.telemetryPosition)
        if ($pi -lt 0) { $pi = 0 }
        if ($ui.CmbTelemetryPos.SelectedIndex -ne $pi) { $ui.CmbTelemetryPos.SelectedIndex = $pi }
    }
    if ($ui.CmbTelemetryScale -and $ui.CmbTelemetryScale.Items.Count -ge 4) {
        $scaleList = @(0.8, 1.0, 1.25, 1.5)
        $si = 1
        for ($i = 0; $i -lt $scaleList.Count; $i++) { if ([double]$script:cfg.telemetryScale -eq $scaleList[$i]) { $si = $i } }
        if ($ui.CmbTelemetryScale.SelectedIndex -ne $si) { $ui.CmbTelemetryScale.SelectedIndex = $si }
    }
    if ($ui.ChkSpeedometer) { $ui.ChkSpeedometer.IsChecked = ($script:cfg.speedometerEnabled -ne $false) }
    if ($ui.CmbSpeedUnit -and $ui.CmbSpeedUnit.Items.Count -ge 2) {
        $sui = if ([string]$script:cfg.speedometerUnit -eq 'mph') { 1 } else { 0 }
        if ($ui.CmbSpeedUnit.SelectedIndex -ne $sui) {
            $prevSuppress = $script:suppressComboEvents
            $script:suppressComboEvents = $true
            try { $ui.CmbSpeedUnit.SelectedIndex = $sui } finally { $script:suppressComboEvents = $prevSuppress }
        }
    }
    $ui.TxtSettingsInfo.Text = "Launcher v$($script:cfg.launcherVersion)`n$(T 'details.config'): $configPath`n$(T 'details.game'): $($script:cfg.gameDir)`n$(T 'details.bcpack'): $($script:cfg.bcpackPath)`n$(T 'details.build'): $($b.name)"
    $pre = [bool]$b.precompiled
    $manifestPath = Get-ManifestPath $b
    $manifestExists = if ($manifestPath) { Test-Path -LiteralPath $manifestPath } else { $false }
    $canCompileCustom = [bool]$b.custom -and $manifestExists
    if ($ui.BtnBuildCompile) { $ui.BtnBuildCompile.IsEnabled = ((-not $pre) -or $canCompileCustom) -and $manifestExists }
    if ($ui.BtnBuildCheck) {
        $ui.BtnBuildCheck.IsEnabled = (-not $updatesOff) -and ([bool]$b.updateRepo -or [bool]$b.custom -or [bool]$b.installer)
        $ui.BtnBuildCheck.ToolTip = if ($updatesOff) { (T 'status.updatesDisabled') } else { '' }
    }
    if ($ui.BtnUpdateAll) { $ui.BtnUpdateAll.IsEnabled = (-not $updatesOff) -and ((((-not $pre) -and $manifestExists) -or [bool]$b.installer -or [bool]$b.custom)) }

    $ui.BtnPlay.IsEnabled = -not $running
    $ui.BtnClose.IsEnabled = $running
    if ($ui.BtnBuildInstall) {
        $ui.BtnBuildInstall.IsEnabled = (-not $updatesOff) -and [bool]$b.installer
        $ui.BtnBuildInstall.ToolTip = if ($updatesOff) { (T 'status.updatesDisabled') } elseif ($b.installer) { T 'build.installDesc' } else { '' }
    }
    if ($ui.BtnCheckUpdates) {
        $ui.BtnCheckUpdates.IsEnabled = -not $updatesOff
        $ui.BtnCheckUpdates.ToolTip = if ($updatesOff) { (T 'status.updatesDisabled') } else { '' }
    }
    if ($ui.BtnCheckCommits) {
        $ui.BtnCheckCommits.IsEnabled = -not $updatesOff
        $ui.BtnCheckCommits.ToolTip = if ($updatesOff) { (T 'status.updatesDisabled') } else { '' }
    }
    if ($ui.BtnInstallCommits) {
        $ui.BtnInstallCommits.IsEnabled = (-not $updatesOff) -and [bool]($script:pendingCommits -and $script:pendingCommits.BuildId -eq [string]$script:buildId)
        $ui.BtnInstallCommits.ToolTip = if ($updatesOff) { (T 'status.updatesDisabled') } else { '' }
    }
    $scriptMode = ($b.launchMode -eq 'script')
    $ui.BtnTranslate.IsEnabled = $scriptMode
    $ui.BtnWarm.IsEnabled = $scriptMode
    $ui.BtnRebuild.IsEnabled = $scriptMode
    $ui.BtnClear.IsEnabled = $true
    $isLarpCustom = [bool]$b.custom -and ($b.engine -eq 'larp' -or $b.process -eq 'larp' -or ([IO.Path]::GetFileNameWithoutExtension([string]$b.exe) -eq 'larp'))
    $dllOk = $isLarpCustom -and (Test-LarpRuntimeLibs $b)
    if ($ui.BtnImportDlls) {
        $ui.BtnImportDlls.IsEnabled = $isLarpCustom -and -not $dllOk
        if (-not $isLarpCustom) { $ui.BtnImportDlls.ToolTip = T 'msg.dllNotLarp' }
        elseif ($dllOk) { $ui.BtnImportDlls.ToolTip = T 'msg.dllAlready' }
        else { $ui.BtnImportDlls.ToolTip = T 'build.importDlls' }
    }
    $script:suppressComboEvents = $true
    try {
        foreach ($cmb in @($ui.CmbChannel, $ui.CmbChannelCustom)) {
            if ($cmb) {
                $cmb.IsEnabled = [bool]$b.custom -or [bool]$b.channelSelect
                if ($cmb.Items.Count -ge 2) {
                    $want = if ([string]$b.channel -eq 'pre') { 1 } else { 0 }
                    if ($cmb.SelectedIndex -ne $want) { $cmb.SelectedIndex = $want }
                }
            }
        }
        if ($ui.CmbVersion) {
            if ($script:versionComboBuild -ne [string]$script:buildId) {
                Set-VersionComboPlaceholder $ui.CmbVersion $b
                $script:versionComboBuild = [string]$script:buildId
                $script:versionPending = $true
            }
            Sync-VersionSelection $ui.CmbVersion $b
        }
        if ($ui.CmbVersionCustom) {
            if ($script:versionComboCustom -ne [string]$script:buildId) {
                Set-VersionComboPlaceholder $ui.CmbVersionCustom $b
                $script:versionComboCustom = [string]$script:buildId
                $script:versionPending = $true
            }
            Sync-VersionSelection $ui.CmbVersionCustom $b
        }
        if ($script:versionPending -and $script:versionTimer) {
            $script:versionTimer.Stop()
            $script:versionTimer.Start()
        }
        if ($ui.CmbConsole) {
            $supportsConsole = ($b.engine -in @('larp', 'victory', 'darner', 'kestrel')) -or (@('larp', 'victory', 'darner', 'kestrel') -contains [string]$b.process) -or [string]$b.process -like 'victory*' -or [string]$b.process -like 'darner*' -or [string]$b.process -like 'kestrel*'
            $ui.CmbConsole.IsEnabled = $supportsConsole
            if ($ui.CmbConsole.Items.Count -ge 2) {
                $wantC = if ([string]$b.console -eq 'series-x') { 1 } else { 0 }
                if ($ui.CmbConsole.SelectedIndex -ne $wantC) { $ui.CmbConsole.SelectedIndex = $wantC }
            }
        }
        if ($ui.CmbGpu) {
            $ui.CmbGpu.IsEnabled = [bool]$b.gpuSwitch
            if ($ui.CmbGpu.Items.Count -ge 2) {
                $wantG = if ([string]$b.gpuVendor -eq 'nvidia') { 1 } else { 0 }
                if ($ui.CmbGpu.SelectedIndex -ne $wantG) { $ui.CmbGpu.SelectedIndex = $wantG }
            }
            if ($b.gpuAssets) { $ui.CmbGpu.ToolTip = T 'build.gpuSwitchDesc' }
            elseif ($b.requiresGpu) {
                $need = ([string]$b.requiresGpu).ToUpperInvariant()
                $other = if ($need -eq 'NVIDIA') { 'AMD' } else { 'NVIDIA' }
                $ui.CmbGpu.ToolTip = ((T 'msg.gpuOnly') -f $need, $other)
            } else { $ui.CmbGpu.ToolTip = '' }
        }
    } finally {
        $script:suppressComboEvents = $false
    }
}

function Update-DefaultBuildList {
    if (-not $ui.LstDefaultBuilds) { return }
    $ui.LstDefaultBuilds.Items.Clear()
    $defaults = @($script:cfg.builds.PSObject.Properties | Where-Object { (-not $_.Value.custom) -or [bool]$_.Value.showInNative })
    $total = 0
    $shown = 0
    foreach ($p in $defaults) {
        $total++
        if (-not (Test-BuildMatchesFilters $p.Value)) { continue }
        $shown++
        $li = New-Object System.Windows.Controls.ListBoxItem
        $li.Tag = $p.Name
        $sp = New-Object System.Windows.Controls.StackPanel
        $head = New-Object System.Windows.Controls.WrapPanel
        $head.Orientation = 'Horizontal'
        $t1 = New-Object System.Windows.Controls.TextBlock
        $t1.Text = [string]$p.Value.name
        $t1.FontWeight = 'SemiBold'
        $t1.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F2EFFA')
        [void]$head.Children.Add($t1)
        $vendor = [string]$p.Value.gpuVendor
        if ($vendor) {
            $badge = New-Object System.Windows.Controls.Border
            $badge.CornerRadius = '4'
            $badge.Padding = '6,1'
            $badge.Margin = '8,0,0,0'
            $badge.VerticalAlignment = 'Center'
            $bt = New-Object System.Windows.Controls.TextBlock
            $bt.FontFamily = 'Segoe UI'
            $bt.FontSize = 9
            $bt.FontWeight = 'Bold'
            if ($vendor -eq 'nvidia') {
                $badge.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#76B900')
                $bt.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#0B0A14')
                $bt.Text = 'NVIDIA'
            } else {
                $badge.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#E64545')
                $bt.Foreground = [System.Windows.Media.Brushes]::White
                $bt.Text = 'AMD'
            }
            $badge.Child = $bt
            [void]$head.Children.Add($badge)
        }
        $pw = Get-PortWatchEntryForBuild $p.Value
        if ($pw) {
            $scNum = $null
            try { $scNum = [double]$pw.Score } catch { }
            if ($null -ne $scNum) {
                $scText = $scNum.ToString('0.#', [Globalization.CultureInfo]::InvariantCulture)
                $reached = [string]$pw.Reached
                $isPlayable = ($reached -in @('playable', 'complete'))
                $badgeText = if ($isPlayable) { (T 'build.playablePct') -f $scText } else { (T 'build.portwatchPct') -f $scText }
                $pb = New-Object System.Windows.Controls.Border
                $pb.CornerRadius = '4'
                $pb.Padding = '6,1'
                $pb.Margin = '8,0,0,0'
                $pb.VerticalAlignment = 'Center'
                $pt = New-Object System.Windows.Controls.TextBlock
                $pt.FontFamily = 'Segoe UI'
                $pt.FontSize = 9
                $pt.FontWeight = 'Bold'
                if ($isPlayable) {
                    $pb.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFB15C')
                    $pt.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#0B0A14')
                } else {
                    $pb.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#2A2445')
                    $pt.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CFCBE6')
                }
                $pt.Text = $badgeText
                $pb.Child = $pt
                $rk = if ($pw.Rank) { [string]$pw.Rank } else { '-' }
                $pb.ToolTip = ((T 'build.portwatchTip') -f $scText, (Get-PortWatchReachedLabel $reached), [string]$pw.Testers, $rk)
                [void]$head.Children.Add($pb)
            }
        }
        if ($script:buildUpdateTags.ContainsKey([string]$p.Name)) {
            $ub = New-Object System.Windows.Controls.Border
            $ub.CornerRadius = '4'
            $ub.Padding = '6,1'
            $ub.Margin = '8,0,0,0'
            $ub.VerticalAlignment = 'Center'
            $ub.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFB15C')
            $ut = New-Object System.Windows.Controls.TextBlock
            $ut.Text = 'UPDATE'
            $ut.FontFamily = 'Segoe UI'
            $ut.FontSize = 9
            $ut.FontWeight = 'Bold'
            $ut.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#0B0A14')
            $ub.Child = $ut
            [void]$head.Children.Add($ub)
        }
        [void]$sp.Children.Add($head)
        $descKey = switch ([string]$p.Name) {
            'larp' { 'build.larpDesc' }
            'larpcity' { 'build.larpcityDesc' }
            'bogdy' { 'build.bogdyDesc' }
            'minixs' { 'build.minixsDesc' }
            'vodka' { 'build.vodkaDesc' }
            'vodkardna' { 'build.vodkardnaDesc' }
            'vodkacontinued' { 'build.vodkacontinuedDesc' }
            default { '' }
        }
        $descText = ''
        if ($descKey) { $descText = T $descKey }
        elseif ($p.Value.PSObject.Properties['description'] -and $p.Value.description) { $descText = [string]$p.Value.description }
        if ($descText) {
            $t2 = New-Object System.Windows.Controls.TextBlock
            $t2.Text = $descText
            $t2.FontSize = 11
            $t2.TextWrapping = 'Wrap'
            $t2.Margin = '0,2,0,0'
            $t2.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
            [void]$sp.Children.Add($t2)
        }
        $li.Content = $sp
        [void]$ui.LstDefaultBuilds.Items.Add($li)
        if ($p.Name -eq $script:buildId) { $li.IsSelected = $true }
    }
    if ($shown -eq 0 -and $total -gt 0) {
        $empty = New-Object System.Windows.Controls.ListBoxItem
        $empty.IsEnabled = $false
        $empty.Content = T 'build.filterNone'
        [void]$ui.LstDefaultBuilds.Items.Add($empty)
    }
    if ($ui.TxtBuildFilterCount) { $ui.TxtBuildFilterCount.Text = ((T 'build.filterCount') -f $shown, $total) }
}

function Update-BuildButtons {
    if ($ui.LstDefaultBuilds) {
        foreach ($li in $ui.LstDefaultBuilds.Items) {
            if ($li -is [System.Windows.Controls.ListBoxItem]) {
                $li.IsSelected = ([string]$li.Tag -eq [string]$script:buildId)
            }
        }
    }
    if ($ui.LstCustomBuilds) {
        foreach ($li in $ui.LstCustomBuilds.Items) {
            if ($li -is [System.Windows.Controls.ListBoxItem]) {
                $li.IsSelected = ([string]$li.Tag -eq [string]$script:buildId)
            }
        }
    }
}
# ----- Multiplayer: server pubblici di AmericasM -----
# AmericasM (https://americasm.tech) e' un programma multiplayer separato: il launcher mostra solo la lista
# dei server e apre il link nell'AmericasM gia' installato. Non lo include, non lo scarica e non tocca le mod.
# La lista viene letta solo quando la pagina e' aperta. Nomi e descrizioni sono scritti dai gestori dei server:
# vengono puliti, accorciati e mostrati solo come testo.
$script:serversListUrl = 'https://americasm.tech/v1/directory'
$script:serversSite = 'https://americasm.tech'
$script:serversMaxBytes = 4MB
$script:serversMaxShown = 60
$script:servers = $null
$script:serversAt = [DateTime]::MinValue
$script:serversError = ''
$script:serversInstalled = $false
$script:serversClient = $null
$script:serversTask = $null
$script:serversResponse = $null
$script:serversStarted = [DateTime]::MinValue
$script:serversTimer = $null

function Test-ServerId([string]$id) { return ($id -cmatch '^cta:[0-9a-f]{32}\z') }
function Get-ServerLink([string]$id) {
    if (-not (Test-ServerId $id)) { return '' }
    return ('americasm://connect/' + $id)
}
function ConvertTo-ServerText($value, [int]$max) {
    if ($value -isnot [string]) { return '' }
    $s = $value
    if ($s.Length -gt 4000) { $s = $s.Substring(0, 4000) }
    $s = $s -replace '[\p{Cc}\u2028\u2029]', ' '
    $s = $s -replace '\p{Cf}', ''
    $s = ($s -replace '\s+', ' ').Trim()
    $info = New-Object System.Globalization.StringInfo($s)
    if ($info.LengthInTextElements -gt $max) { $s = $info.SubstringByTextElements(0, $max).TrimEnd() + '...' }
    return $s
}
function ConvertTo-ServerCount($value) {
    if (($value -is [int] -or $value -is [long]) -and $value -ge 0 -and $value -le 100000) { return [int]$value }
    return 0
}
# Restituisce $null se la risposta non e' una lista; le voci non valide vengono saltate.
function ConvertFrom-ServerList([string]$json) {
    if (-not $json -or $json.TrimStart()[0] -ne '[') { return $null }
    try { $raw = ConvertFrom-Json -InputObject $json -ErrorAction Stop } catch { return $null }
    $seen = @{}
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($s in @($raw)) {
        if ($list.Count -ge 500) { break }
        if ($s -isnot [System.Management.Automation.PSCustomObject]) { continue }
        if ($s.server_id -isnot [string] -or -not (Test-ServerId $s.server_id) -or $seen.ContainsKey($s.server_id)) { continue }
        $name = ConvertTo-ServerText $s.name 80
        if (-not $name) { continue }
        $seen[$s.server_id] = $true
        $tags = @()
        if ($s.tags -is [array]) { $tags = @($s.tags | ForEach-Object { ConvertTo-ServerText $_ 24 } | Where-Object { $_ } | Select-Object -First 6) }
        $about = ConvertTo-ServerText $s.description 200
        $list.Add([pscustomobject]@{
            Id = [string]$s.server_id
            Name = $name
            About = $about
            Tags = $tags
            Search = (($name + ' ' + $about + ' ' + ($tags -join ' ')).ToLowerInvariant())
            Players = (ConvertTo-ServerCount $s.players)
            Places = (ConvertTo-ServerCount $s.max_players)
            Whitelist = ($s.whitelisted -is [bool] -and $s.whitelisted)
        })
    }
    return , @($list | Sort-Object -Property @{ Expression = 'Players'; Descending = $true }, @{ Expression = 'Name'; Descending = $false })
}
function Get-LinkProgram([string]$command) {
    if ($command -match '^\s*"([^"]+)"' -or $command -match '^\s*([^"\s]+)') { return $Matches[1] }
    return ''
}
function Test-AmericasM {
    try {
        $key = [Microsoft.Win32.Registry]::ClassesRoot.OpenSubKey('americasm\shell\open\command')
        if (-not $key) { return $false }
        try { $exe = Get-LinkProgram ([string]$key.GetValue('')) } finally { $key.Close() }
        return [bool]($exe -and (Test-Path -LiteralPath $exe -PathType Leaf))
    } catch { return $false }
}
function Test-AnyBuildRunning {
    foreach ($p in $script:cfg.builds.PSObject.Properties) {
        if ($p.Value.process -and (Get-Process -Name ([string]$p.Value.process) -ErrorAction SilentlyContinue)) { return $true }
    }
    return $false
}

function Stop-ServersRequest {
    if ($script:serversTimer) { $script:serversTimer.Stop() }
    try { if ($script:serversResponse) { $script:serversResponse.Dispose() } } catch { }
    try { if ($script:serversClient) { $script:serversClient.CancelPendingRequests(); $script:serversClient.Dispose() } } catch { }
    $script:serversResponse = $null; $script:serversTask = $null; $script:serversClient = $null
}
function Complete-ServersRequest([string]$err, $list) {
    Stop-ServersRequest
    $script:serversError = $err
    if (-not $err) { $script:servers = $list; $script:serversAt = Get-Date } else { $script:servers = $null }
    Refresh-ServersPage
}
function Start-ServersRequest {
    if ($script:serversClient) { return }
    $script:serversError = ''
    try {
        Add-Type -AssemblyName System.Net.Http -ErrorAction SilentlyContinue
        $handler = New-Object System.Net.Http.HttpClientHandler
        $handler.AllowAutoRedirect = $false
        $handler.UseCookies = $false
        $script:serversClient = New-Object System.Net.Http.HttpClient($handler)
        $script:serversClient.Timeout = [TimeSpan]::FromSeconds(20)
        $script:serversClient.DefaultRequestHeaders.UserAgent.ParseAdd('Spectre-Launcher-VI/' + $script:appVersion)
        $script:serversClient.DefaultRequestHeaders.Accept.ParseAdd('application/json')
        $script:serversStarted = Get-Date
        $script:serversTask = $script:serversClient.GetAsync($script:serversListUrl, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead)
        if (-not $script:serversTimer) {
            $script:serversTimer = New-Object System.Windows.Threading.DispatcherTimer
            $script:serversTimer.Interval = [TimeSpan]::FromMilliseconds(150)
            $script:serversTimer.Add_Tick({ $script:lastTimer = 'servers'; Update-ServersRequest })
        }
        $script:serversTimer.Start()
    } catch { Complete-ServersRequest 'offline' $null }
}
# Prima arrivano le intestazioni, poi il testo con un limite di dimensione: la finestra non si blocca mai.
function Update-ServersRequest {
    $task = $script:serversTask
    if (-not $task) { Stop-ServersRequest; return }
    if (-not $task.IsCompleted) {
        if (((Get-Date) - $script:serversStarted).TotalSeconds -gt 20) { Complete-ServersRequest 'offline' $null }
        return
    }
    $failed = ($task.IsFaulted -or $task.IsCanceled)
    if (-not $script:serversResponse) {
        if ($failed) { Complete-ServersRequest 'offline' $null; return }
        $script:serversResponse = $task.Result
        if (-not $script:serversResponse.IsSuccessStatusCode) { Complete-ServersRequest 'answer' $null; return }
        $script:serversTask = $script:serversResponse.Content.LoadIntoBufferAsync($script:serversMaxBytes)
        return
    }
    if ($failed) { Complete-ServersRequest 'answer' $null; return }
    $list = $null
    try { $list = ConvertFrom-ServerList ([Text.Encoding]::UTF8.GetString($script:serversResponse.Content.ReadAsByteArrayAsync().Result)) } catch { $list = $null }
    if ($null -eq $list) { Complete-ServersRequest 'answer' $null } else { Complete-ServersRequest '' $list }
}
function Open-ServersPage([switch]$Force) {
    $script:serversInstalled = Test-AmericasM
    if ($Force -or $null -eq $script:servers -or ((Get-Date) - $script:serversAt).TotalSeconds -ge 60) { Start-ServersRequest }
    Refresh-ServersPage
}
function Join-Server([string]$id) {
    $link = Get-ServerLink $id
    if (-not $link) { return }
    if (Test-AnyBuildRunning) { Show-Notification (T 'servers.title') (T 'servers.closeGame') 'warning'; return }
    $script:serversInstalled = Test-AmericasM
    if (-not $script:serversInstalled) { Refresh-ServersPage; return }
    try {
        Start-Process $link
        Show-Notification (T 'servers.title') (T 'servers.opening') 'info'
    } catch { Show-Notification (T 'servers.title') (T 'servers.openFail') 'error' }
}

function Refresh-ServersPage {
    if (-not $ui.PnlServers) { return }
    $loading = [bool]$script:serversClient
    $ui.BtnServersRefresh.IsEnabled = -not $loading
    $ui.TxtServersApp.Text = if ($script:serversInstalled) { T 'servers.installed' } else { T 'servers.missing' }
    $ui.BtnServersSite.Visibility = if ($script:serversInstalled) { 'Collapsed' } else { 'Visible' }
    $ui.PnlServers.ItemsSource = $null
    if ($loading) { $ui.TxtServersStatus.Text = T 'servers.loading'; return }
    if ($script:serversError) { $ui.TxtServersStatus.Text = T ('servers.' + $script:serversError); return }
    if (-not $script:servers) { $ui.TxtServersStatus.Text = T 'servers.none'; return }
    $words = @(([string]$ui.TxtServersSearch.Text).ToLowerInvariant() -split '\s+' | Where-Object { $_ })
    $whitelist = T 'servers.whitelist'; $whitelistTip = T 'servers.whitelistTip'; $full = T 'servers.full'
    $playersTip = T 'servers.playersTip'; $join = T 'servers.join'
    $rows = New-Object System.Collections.Generic.List[object]
    # La lista e' gia' ordinata: si mostrano i server piu' pieni, gli altri si trovano con la ricerca.
    foreach ($server in $script:servers) {
        if ($rows.Count -ge $script:serversMaxShown) { break }
        $match = $true
        foreach ($word in $words) { if ($server.Search.IndexOf($word) -lt 0) { $match = $false; break } }
        if (-not $match) { continue }
        $rows.Add([pscustomobject]@{
            Id = $server.Id; Name = $server.Name; About = $server.About; Tags = ($server.Tags -join '  /  ')
            Count = "$($server.Players) / $(if ($server.Places -gt 0) { $server.Places } else { '?' })"
            CanJoin = $script:serversInstalled; Join = $join; PlayersTip = $playersTip
            Whitelist = $whitelist; WhitelistTip = $whitelistTip; Full = $full
            AboutVisible = $(if ($server.About) { 'Visible' } else { 'Collapsed' })
            TagsVisible = $(if ($server.Tags.Count -gt 0) { 'Visible' } else { 'Collapsed' })
            WhitelistVisible = $(if ($server.Whitelist) { 'Visible' } else { 'Collapsed' })
            FullVisible = $(if ($server.Places -gt 0 -and $server.Players -ge $server.Places) { 'Visible' } else { 'Collapsed' })
        })
    }
    if ($rows.Count -eq 0) { $ui.TxtServersStatus.Text = T 'servers.noMatch'; return }
    $ui.PnlServers.ItemsSource = $rows
    $ui.TxtServersStatus.Text = (T 'servers.shown') -f $rows.Count, @($script:servers).Count
}

function Get-SearchEntries {
    return @(
        [pscustomobject]@{ Title=(T 'nav.home'); Hint=(T 'home.subtitle'); Keywords='home inizia start avvio principale'; Page='home'; Control='BtnPlay' },
        [pscustomobject]@{ Title=(T 'home.play'); Hint=(T 'home.playDesc'); Keywords='avvia gioco play start launch giocare'; Page='home'; Control='BtnPlay' },
        [pscustomobject]@{ Title=(T 'home.close'); Hint=(T 'home.closeDesc'); Keywords='chiudi gioco close game'; Page='home'; Control='BtnClose' },
        [pscustomobject]@{ Title=(T 'home.quickSetup'); Hint=(T 'home.quickSetupDesc'); Keywords='setup consigliato gpu automatico auto detect'; Page='home'; Control='BtnQuickSetup' },
        [pscustomobject]@{ Title=(T 'home.guide'); Hint=(T 'home.stepsTitle'); Keywords='guida aiuto help tutorial come si usa'; Page='home'; Control='BtnGuide' },
        [pscustomobject]@{ Title=(T 'nav.build'); Hint=(T 'build.subtitle'); Keywords='build scegli cambiare selezione gpu amd nvidia versione canale console'; Page='build'; Control='LstDefaultBuilds' },
        [pscustomobject]@{ Title=(T 'build.filterGpu') + ' / ' + (T 'build.filterOs'); Hint=(T 'build.portwatchDesc'); Keywords='filtro filtra gpu amd nvidia intel windows linux portwatch classifica giocabile percentuale'; Page='build'; Control='LstDefaultBuilds' },
        [pscustomobject]@{ Title=(T 'nav.launch'); Hint=(T 'launchOptions.desc'); Keywords='opzioni avvio launch options video prestazioni fps grafica'; Page='launch'; Control='PnlLaunchOptions' },
        [pscustomobject]@{ Title=(T 'opt.streamBudget'); Hint=(T 'opt.desc.streamBudget'); Keywords='stream budget memoria vram texture streaming mb'; Page='launch'; Control='PnlLaunchOptions' },
        [pscustomobject]@{ Title=(T 'opt.frameRate'); Hint=(T 'opt.desc.frameRate'); Keywords='frame rate fps limite'; Page='launch'; Control='PnlLaunchOptions' },
        [pscustomobject]@{ Title=(T 'opt.upscaler'); Hint=(T 'opt.desc.upscaler'); Keywords='upscaler dlss fsr xess qualita'; Page='launch'; Control='PnlLaunchOptions' },
        [pscustomobject]@{ Title=(T 'opt.antiLag'); Hint=(T 'opt.desc.antiLag'); Keywords='anti lag reflex latenza input'; Page='launch'; Control='PnlLaunchOptions' },
        [pscustomobject]@{ Title=(T 'nav.optimize'); Hint=(T 'optimize.desc'); Keywords='ottimizzazione prestazioni performance flag cpu gpu'; Page='optimize'; Control='PnlOptimize' },
        [pscustomobject]@{ Title=(T 'nav.servers'); Hint=(T 'servers.desc'); Keywords='multiplayer server online americasm giocare amici'; Page='servers'; Control='TxtServersSearch' },
        [pscustomobject]@{ Title=(T 'nav.mods'); Hint=(T 'mods.desc'); Keywords='mods mod installa aggiorna local achievements fp drivecam simulation homestead case abitazioni arreda mobili cane gatto animali'; Page='mods'; Control='PnlMods' },
        [pscustomobject]@{ Title=(T 'nav.saves'); Hint=(T 'saves.desc'); Keywords='salvataggi backup save importa esporta ripristina'; Page='saves'; Control='CmbBackup' },
        [pscustomobject]@{ Title=(T 'updates.backup'); Hint=(T 'updates.backupDesc'); Keywords='backup salvataggi copia'; Page='updates'; Control='BtnBackup' },
        [pscustomobject]@{ Title=(T 'nav.updates'); Hint=(T 'updates.checkDesc'); Keywords='aggiornamenti update commit release prepare'; Page='updates'; Control='BtnCheckUpdates' },
        [pscustomobject]@{ Title=(T 'nav.custom'); Hint=(T 'build.customDesc'); Keywords='build custom github zip compila eseguibile aggiungi'; Page='custom'; Control='TxtCustomUrl' },
        [pscustomobject]@{ Title=(T 'nav.pipes'); Hint=(T 'pipes.clearDesc'); Keywords='shader pipeline cache traduci warm pulisci'; Page='pipes'; Control='BtnClear' },
        [pscustomobject]@{ Title=(T 'nav.patch'); Hint=(T 'patch.pagingDesc'); Keywords='paging pagefile defender esclusioni patch sistema'; Page='patch'; Control='BtnPaging' },
        [pscustomobject]@{ Title=(T 'nav.launcher'); Hint=(T 'launcher.updateDesc'); Keywords='launcher aggiorna diagnostica log cartella zip'; Page='launcher'; Control='BtnLauncherUpdate' },
        [pscustomobject]@{ Title=(T 'launcher.diagnostics'); Hint=(T 'launcher.diagnosticsDesc'); Keywords='diagnostica export zip log supporto'; Page='launcher'; Control='BtnExportDiagnostics' },
        [pscustomobject]@{ Title=(T 'nav.overlay'); Hint=(T 'overlay.subtitle'); Keywords='overlay hud telemetria telemetry mod menu tachimetro speedometer km/h mph'; Page='overlay'; Control='ChkSpeedometer' },
        [pscustomobject]@{ Title=(T 'overlay.speedTitle'); Hint=(T 'overlay.speedDesc'); Keywords='tachimetro speedometer velocita speed kmh mph auto veicolo overlay'; Page='overlay'; Control='ChkSpeedometer' },
        [pscustomobject]@{ Title=(T 'settings.title'); Hint=(T 'settings.subtitle'); Keywords='impostazioni settings cartella gioco bcpack lingua'; Page='settings'; Control='TxtGamePath' },
        [pscustomobject]@{ Title=(T 'settings.modMenu'); Hint=(T 'settings.modMenuDesc'); Keywords='mod menu cheat vise f6 spectre single player'; Page='overlay'; Control='ChkModMenu' },
        [pscustomobject]@{ Title=(T 'settings.telemetry'); Hint=(T 'settings.telemetryPos'); Keywords='telemetria f8 fps overlay'; Page='overlay'; Control='ChkTelemetry' },
        [pscustomobject]@{ Title=(T 'settings.bcpackLabel'); Hint=(T 'settings.bcpackDesc'); Keywords='bcpack tables victory bogdy'; Page='settings'; Control='TxtBcpackPath' }
    )
}

function Find-SearchEntries([string]$query) {
    $q = ([string]$query).ToLowerInvariant() -replace '\s+', ' '
    $q = $q.Trim()
    if (-not $q) { return @() }
    $tokens = @($q -split ' ' | Where-Object { $_ })
    $out = @()
    foreach ($entry in @(Get-SearchEntries)) {
        $hay = (([string]$entry.Title) + ' ' + ([string]$entry.Hint) + ' ' + ([string]$entry.Keywords)).ToLowerInvariant()
        $ok = $true
        foreach ($tok in $tokens) {
            if ($hay.IndexOf($tok) -lt 0) { $ok = $false; break }
        }
        if ($ok) { $out += $entry }
    }
    return $out
}

function New-SearchResultButton($item) {
    $btn = New-Object System.Windows.Controls.Button
    $btn.Style = $win.FindResource('Btn')
    $btn.Height = 46
    $btn.Margin = '0,0,0,4'
    $btn.HorizontalContentAlignment = 'Left'
    $sp = New-Object System.Windows.Controls.StackPanel
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = [string]$item.Title
    $t.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F2EFFA')
    $t.FontFamily = 'Segoe UI'
    $t.FontSize = 12.5
    $t.FontWeight = 'SemiBold'
    [void]$sp.Children.Add($t)
    $h = New-Object System.Windows.Controls.TextBlock
    $h.Text = (([string]$item.Hint) -replace '\s+', ' ')
    $h.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8F89AD')
    $h.FontFamily = 'Segoe UI'
    $h.FontSize = 10.5
    $h.TextTrimming = 'CharacterEllipsis'
    [void]$sp.Children.Add($h)
    $btn.Content = $sp
    $btn.Add_Click({ param($s, $e) Invoke-SearchResult $item }.GetNewClosure())
    return $btn
}

function Invoke-SearchResult($item) {
    if (-not $item) { return }
    if ($ui.PnlSearchResults) { $ui.PnlSearchResults.Visibility = 'Collapsed' }
    try { $ui.TxtSearch.Text = '' } catch { }
    Show-Page ([string]$item.Page)
    if ([string]$item.Page -eq 'launch') { try { Refresh-LaunchOptions } catch { } }
    if ([string]$item.Control) {
        try {
            $ctrl = $win.FindName([string]$item.Control)
            if ($ctrl) {
                try { $ctrl.BringIntoView() } catch { }
                try { if ($ctrl -is [System.Windows.Controls.TextBox]) { $null = $ctrl.Focus() } } catch { }
            }
        } catch { }
    }
}

function Update-SearchResults {
    if (-not $ui.TxtSearch) { return }
    $q = ([string]$ui.TxtSearch.Text).Trim()
    if ($ui.TxtSearchHint) { $ui.TxtSearchHint.Visibility = if ($q) { 'Collapsed' } else { 'Visible' } }
    if ($ui.BtnSearchClear) { $ui.BtnSearchClear.Visibility = if ($q) { 'Visible' } else { 'Collapsed' } }
    if (-not $ui.PnlSearchResults -or -not $ui.PnlSearchList) { return }
    $ui.PnlSearchList.Children.Clear()
    if (-not $q) {
        $script:searchMatches = @()
        $ui.PnlSearchResults.Visibility = 'Collapsed'
        return
    }
    $found = @(Find-SearchEntries $q)
    $script:searchMatches = $found
    if ($found.Count -eq 0) {
        $tb = New-Object System.Windows.Controls.TextBlock
        $tb.Text = T 'search.noResults'
        $tb.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CFCBE6')
        $tb.FontFamily = 'Segoe UI'
        $tb.FontSize = 11.5
        $tb.TextWrapping = 'Wrap'
        $tb.Margin = '6,6,6,6'
        [void]$ui.PnlSearchList.Children.Add($tb)
    } else {
        $hd = New-Object System.Windows.Controls.TextBlock
        $hd.Text = "$(T 'search.resultsTitle') ($($found.Count))"
        $hd.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFB15C')
        $hd.FontFamily = 'Segoe UI'
        $hd.FontSize = 10.5
        $hd.FontWeight = 'Bold'
        $hd.Margin = '6,2,0,6'
        [void]$ui.PnlSearchList.Children.Add($hd)
        $shown = 0
        foreach ($m in $found) {
            if ($shown -ge 12) { break }
            [void]$ui.PnlSearchList.Children.Add((New-SearchResultButton $m))
            $shown++
        }
    }
    $ui.PnlSearchResults.Visibility = 'Visible'
}

function Show-Page([string]$name) {
    if ($ui.PnlSearchResults) { $ui.PnlSearchResults.Visibility = 'Collapsed' }
    $pages = @{ home = $ui.PageHome; build = $ui.PageBuild; custom = $ui.PageCustom; updates = $ui.PageUpdates; pipes = $ui.PagePipes; patch = $ui.PagePatch; launch = $ui.PageLaunch; optimize = $ui.PageOptimize; servers = $ui.PageServers; mods = $ui.PageMods; overlay = $ui.PageOverlay; saves = $ui.PageSaves; launcher = $ui.PageLauncher; settings = $ui.PageSettings }
    foreach ($k in $pages.Keys) { $pages[$k].Visibility = if ($k -eq $name) { 'Visible' } else { 'Collapsed' } }
    $nav = @{ home = $ui.BtnNavHome; build = $ui.BtnNavBuild; custom = $ui.BtnNavCustom; updates = $ui.BtnNavUpdates; pipes = $ui.BtnNavPipes; patch = $ui.BtnNavPatch; launch = $ui.BtnNavLaunch; optimize = $ui.BtnNavOptimize; servers = $ui.BtnNavServers; mods = $ui.BtnNavMods; overlay = $ui.BtnNavOverlay; saves = $ui.BtnNavSaves; launcher = $ui.BtnNavLauncher }
    $on = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#33FF3D8B')
    foreach ($k in $nav.Keys) { $nav[$k].Background = if ($k -eq $name) { $on } else { [System.Windows.Media.Brushes]::Transparent } }
    if ($name -eq 'saves' -or $name -eq 'home') { try { Refresh-SaveSummary } catch { } }
    if ($name -eq 'saves') { try { Refresh-BackupList } catch { } }
    if ($name -eq 'optimize') { try { Refresh-OptimizePage } catch { } }
    if ($name -eq 'servers') { try { Open-ServersPage } catch { } }
    if ($name -eq 'mods') { try { Refresh-ModsPage } catch { } }
    if ($name -eq 'overlay') { try { Update-ModMenuState; Update-Status } catch { } }
    try {
        $ui.PageScroll.ScrollToVerticalOffset(0)
        $win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::ContextIdle, [Action]{
            try { $ui.PageScroll.ScrollToVerticalOffset(0) } catch { }
        }) | Out-Null
    } catch { }
}
function Set-Build([string]$id) {
    if (@($script:cfg.builds.PSObject.Properties.Name) -notcontains $id) { return }
    $script:buildId = $id
    $script:pendingCommits = $null
    if ($ui.TxtCommitStatus) { $ui.TxtCommitStatus.Text = '' }
    $script:cfg.selectedBuild = $id
    Save-Config
    Update-BuildButtons
    Update-Status
    Add-LogT 'log.selected' @($script:cfg.builds.$id.name)
    Reset-CrashWatch
    Update-CrashMonitor
    try { Refresh-LaunchOptions } catch { }
    try { if ($ui.PageOptimize -and $ui.PageOptimize.Visibility -eq 'Visible') { Refresh-OptimizePage } } catch { }
    try { if ($ui.PageMods -and $ui.PageMods.Visibility -eq 'Visible') { Refresh-ModsPage } } catch { }
    try { Update-ModMenuState } catch { }
    $b = Get-Build
    if ($b -and $b.custom) {
        try {
            $snap = "{0}|{1}|{2}|{3}|{4}" -f $b.exe, $b.process, $b.launchMode, $b.engine, $b.launchArgs
            Initialize-CustomBuild $b
            if (("{0}|{1}|{2}|{3}|{4}" -f $b.exe, $b.process, $b.launchMode, $b.engine, $b.launchArgs) -ne $snap) {
                Update-Status
                try { Refresh-LaunchOptions } catch { }
            }
        } catch { }
    }
    try {
        $n = Sync-FamilySaves $b
        try { Refresh-SaveSummary } catch { }
        if ($n -eq 0) { Add-LogT 'log.savesAligned' @($b.name) }
    } catch { Add-LogT 'log.savesSyncFail' @($_.Exception.Message) }
    try { Start-AutoBuildUpdateCheck } catch { }
}

function Set-SelectedChannel([int]$idx) {
    if ($script:suppressComboEvents) { return }
    $b = Get-Build
    if (-not $b -or -not ($b.custom -or $b.channelSelect)) { return }
    $val = if ($idx -eq 1) { 'pre' } else { 'stable' }
    $current = if ([string]$b.channel -eq 'pre') { 'pre' } else { 'stable' }
    if ($val -eq $current) { return }
    $b | Add-Member -NotePropertyName channel -NotePropertyValue $val -Force
    $b | Add-Member -NotePropertyName version -NotePropertyValue '' -Force
    $script:versionComboBuild = ''
    $script:versionComboCustom = ''
    Save-Config
    $ch = if ($val -eq 'pre') { 'pre-release/RC' } else { 'stable' }
    Add-LogT 'log.channel' @($b.name, $ch)
    $want = if ($val -eq 'pre') { 1 } else { 0 }
    foreach ($cmb in @($ui.CmbChannel, $ui.CmbChannelCustom)) {
        if ($cmb -and $cmb.SelectedIndex -ne $want) { $cmb.SelectedIndex = $want }
    }
    Update-Status
}

function Set-SelectedGpu([int]$idx) {
    if ($script:suppressComboEvents) { return }
    $b = Get-Build
    if (-not $b -or -not $b.gpuSwitch) { return }
    $vendor = if ($idx -eq 1) { 'nvidia' } else { 'amd' }
    if ([string]$b.gpuVendor -eq $vendor) { return }
    $b | Add-Member -NotePropertyName gpuVendor -NotePropertyValue $vendor -Force
    $targetFilter = ''
    if ([string]$b.installer -eq 'larpcity' -or $script:buildId -eq 'larpcity') {
        if ($vendor -eq 'nvidia') {
            $b.repo = 'run-larpcity-nvidia'; $b.runtime = 'run-larpcity-nvidia'; $b.home = 'run-larpcity-nvidia'
            $b.buildInfo = 'build-info-larpcity-nvidia.txt'; $b.assetFilter = 'windows-nvidia'
        } else {
            $b.repo = 'run-larpcity'; $b.runtime = 'run-larpcity'; $b.home = 'run-larpcity'
            $b.buildInfo = 'build-info-larpcity.txt'; $b.assetFilter = 'windows-amd'
        }
        $targetFilter = [string]$b.assetFilter
    } elseif ($b.gpuAssets) {
        try { $targetFilter = [string]$b.gpuAssets.$vendor } catch { }
        if ($targetFilter) { $b.assetFilter = $targetFilter }
    }
    Save-Config
    Update-DefaultBuildList
    Update-Status
    try { Refresh-LaunchOptions } catch { }
    try { Sync-FamilySaves $b } catch { Add-LogT 'log.savesSyncFail' @($_.Exception.Message) }
    Add-LogT 'log.gpuSelected' @($b.name, $vendor.ToUpperInvariant())
    if (-not $targetFilter) { return }
    $exe = Get-ExePath $b
    $needInstall = -not (Test-Path -LiteralPath $exe)
    if (-not $needInstall) {
        $tagInstalled = Get-BuildInfoTag $b
        $rel = $null
        try { $rel = Get-TargetRelease $b } catch { }
        if ($rel -and [string]$rel.tag_name -and [string]$tagInstalled -ne [string]$rel.tag_name) { $needInstall = $true }
    }
    if ($needInstall) {
        $ans = Show-Confirm (T 'app.title') ((T 'confirm.installGpuVariant') -f $b.name, $vendor.ToUpperInvariant())
        if ($ans -eq 'Yes') {
            Install-LarpRuntime $b
            return
        }
        Add-LogT 'log.gpuVariantMissing' @($b.name, $vendor.ToUpperInvariant())
    }
}

function Expand-RepoArchive([string]$repoUrl, [string]$dest, [string]$ref = 'HEAD') {
    $base = ($repoUrl.TrimEnd('/') -replace '\.git$', '')
    $archiveUrl = ''
    if ($base -match '^https://github\.com/[^/]+/[^/]+$') {
        $archiveUrl = $base + '/archive/' + $ref + '.zip'
    } else {
        $forgeInfo = ConvertTo-ForgeRepoInfo $base
        if ($forgeInfo -and -not $forgeInfo.IsGitHub) {
            $archiveUrl = "https://$($forgeInfo.Host)/api/v1/repos/$($forgeInfo.FullName)/archive/$ref.zip"
        }
    }
    if (-not $archiveUrl) { throw 'URL repository non valido' }
    $zip = Join-Path $env:TEMP ('spectre-repo-' + [guid]::NewGuid().ToString('N') + '.zip')
    $tmp = Join-Path $env:TEMP ('spectre-repo-' + [guid]::NewGuid().ToString('N'))
    try {
        Invoke-WebRequest -Uri $archiveUrl -OutFile $zip -UseBasicParsing -TimeoutSec 300
        New-Item -ItemType Directory -Force -Path $tmp | Out-Null
        Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
        $inner = Get-ChildItem -LiteralPath $tmp -Directory -Force -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $inner) { throw 'Archivio ZIP vuoto' }
        New-Item -ItemType Directory -Force -Path $dest | Out-Null
        Get-ChildItem -LiteralPath $inner.FullName -Force | ForEach-Object {
            Move-Item -LiteralPath $_.FullName -Destination $dest -Force
        }
    } finally {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Get-CustomSlug([string]$name) {
    $slug = ($name.ToLowerInvariant() -replace '[^a-z0-9._-]', '-').Trim('-')
    if (-not $slug) { $slug = 'build' }
    $base = $slug
    $i = 2
    $names = @($script:cfg.builds.PSObject.Properties.Name)
    while (($names -contains $slug) -or (Test-Path -LiteralPath (Join-Path $root "builds\custom\$slug"))) {
        $slug = "$base-$i"
        $i++
    }
    return $slug
}

function Test-CargoToolchain {
    $cargoOk = $false
    try {
        if ([IO.Path]::IsPathRooted([string]$script:cargo)) { $cargoOk = Test-Path -LiteralPath ([string]$script:cargo) }
        else { $cargoOk = [bool](Get-Command ([string]$script:cargo) -ErrorAction SilentlyContinue) }
    } catch { }
    if (-not $cargoOk) { return @{ Ok = $false; Why = 'Rust/cargo' } }
    $pf86 = [Environment]::GetFolderPath('ProgramFilesX86')
    $vswhere = Join-Path $pf86 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path -LiteralPath $vswhere)) { return @{ Ok = $false; Why = 'Visual Studio Build Tools' } }
    $vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
    if (-not $vs) { return @{ Ok = $false; Why = 'Visual Studio Build Tools (C++)' } }
    return @{ Ok = $true; Why = '' }
}

function Install-Toolchain([string]$why) {
    $ans = Show-Confirm (T 'app.title') ((T 'confirm.toolchain') -f $why)
    if ($ans -ne 'Yes') { return $false }
    $ensure = Join-Path $root 'ENSURE-TOOLCHAIN.ps1'
    if (-not (Test-Path -LiteralPath $ensure)) {
        try {
            $rawEnsure = 'https://raw.githubusercontent.com/SpectreHertz/SpectreLauncherVI/main/ENSURE-TOOLCHAIN.ps1'
            Invoke-WebRequest -Uri $rawEnsure -OutFile $ensure -UseBasicParsing -TimeoutSec 25
            Add-LogT 'log.toolchainDownloaded'
        } catch { Add-LogT 'log.ensureFail' @($_.Exception.Message) }
    }
    if (-not (Test-Path -LiteralPath $ensure)) {
        Show-Notification (T 'app.title') (T 'msg.toolchainMissing') 'error' 10
        return $false
    }
    Add-LogT 'log.prereqInstall'
    try {
        Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$ensure`"" -Wait -WindowStyle Normal
    } catch {
        Add-LogT 'log.uacFail' @($_.Exception.Message)
        return $false
    }
    $cand = Join-Path $env:USERPROFILE '.cargo\bin\cargo.exe'
    if (Test-Path -LiteralPath $cand) { $script:cargo = $cand }
    $tc = Test-CargoToolchain
    if (-not $tc.Ok) {
        Show-Notification (T 'app.title') ((T 'msg.customToolchainFail') + "`n`n" + $tc.Why) 'warning' 8
        return $false
    }
    return $true
}

function Update-CustomList {
    if (-not $ui.LstCustomBuilds) { return }
    $ui.LstCustomBuilds.Items.Clear()
    $customs = @($script:cfg.builds.PSObject.Properties | Where-Object { $_.Value.custom -and -not $_.Value.showInNative })
    foreach ($p in $customs) {
        $li = New-Object System.Windows.Controls.ListBoxItem
        $nameText = [string]$p.Value.name
        $pw = Get-PortWatchEntryForBuild $p.Value
        if ($pw) {
            try {
                $scText = ([double]$pw.Score).ToString('0.#', [Globalization.CultureInfo]::InvariantCulture)
                $label = if ([string]$pw.Reached -in @('playable', 'complete')) { (T 'build.playablePct') -f $scText } else { (T 'build.portwatchPct') -f $scText }
                $nameText = "$nameText  -  $label"
            } catch { }
        }
        $li.Content = $nameText
        $li.Tag = $p.Name
        $li.ToolTip = [string]$p.Value.repoUrl
        [void]$ui.LstCustomBuilds.Items.Add($li)
        if ($p.Name -eq $script:buildId) { $li.IsSelected = $true }
    }
    if ($customs.Count -eq 0) { $ui.TxtCustomStatus.Text = T 'build.customEmpty' }
    else { $ui.TxtCustomStatus.Text = (T 'build.customCount') -f $customs.Count }
}

function Get-AvviaScriptRel {
    if (Test-Path -LiteralPath (Join-Path $root 'AVVIA-REVICTORY.ps1')) { return 'AVVIA-REVICTORY.ps1' }
    return 'scripts\AVVIA-REVICTORY.ps1'
}

function Get-ChiudiScriptRel {
    if (Test-Path -LiteralPath (Join-Path $root 'CHIUDI-REVICTORY.ps1')) { return 'CHIUDI-REVICTORY.ps1' }
    return 'scripts\CHIUDI-REVICTORY.ps1'
}

function Test-LarpRuntimeLibs($b) {
    if (-not $b) { return $false }
    $exeName = ''
    try { $exeName = [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) } catch { }
    if ($b.process -ne 'larp' -and $exeName -ne 'larp') { return $false }
    $exeDir = Split-Path -Parent (Get-ExePath $b)
    if (-not $exeDir -or -not (Test-Path -LiteralPath $exeDir)) { return $false }
    $required = @(
        'fsr\amd_fidelityfx_framegeneration_dx12.dll',
        'fsr\amd_fidelityfx_upscaler_dx12.dll',
        'fsr\amd_fidelityfx_loader_dx12.dll',
        'D3D12\D3D12Core.dll'
    )
    foreach ($r in $required) {
        if (-not (Test-Path -LiteralPath (Join-Path $exeDir $r))) { return $false }
    }
    $sr = Join-Path $exeDir 'shader-replace'
    if (-not (Test-Path -LiteralPath $sr)) { return $false }
    if (-not (Test-Path -Path (Join-Path $sr '*.dxil'))) { return $false }
    return $true
}

function Sync-LarpRuntimeLibs($b) {
    if (-not $b -or -not $b.custom) { return }
    $exeName = ''
    try { $exeName = [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) } catch { }
    if ($b.process -ne 'larp' -and $exeName -ne 'larp') { return }
    $repo = Get-RepoPath $b
    $exeDir = Split-Path -Parent (Get-ExePath $b)
    if (-not $exeDir) { return }
    New-Item -ItemType Directory -Force -Path $exeDir | Out-Null
    $names = @('fsr', 'dlss', 'D3D12', 'shader-replace')
    if (Test-LarpRuntimeLibs $b) { return }
    $cache = Join-Path $repo '.runtime'
    $cacheBin = Join-Path $cache 'bin'
    $cacheFsr = Join-Path $cacheBin 'fsr\amd_fidelityfx_framegeneration_dx12.dll'
    if (-not (Test-Path -LiteralPath $cacheFsr)) {
        $localBin = Join-Path $repo 'bin'
        if (Test-Path -LiteralPath (Join-Path $localBin 'fsr')) {
            New-Item -ItemType Directory -Force -Path $cacheBin | Out-Null
            foreach ($n in $names) {
                $s = Join-Path $localBin $n
                if (Test-Path -LiteralPath $s) { Copy-Item -LiteralPath $s -Destination (Join-Path $cacheBin $n) -Recurse -Force }
            }
        } else {
            try {
                Add-LogT 'log.downloadLibs' @($b.name)
                $rel = Get-TargetRelease $b
                $asset = $rel.assets | Where-Object { $_.name -match '\.zip$' -and $_.name -notmatch 'linux|proton' } |
                    Sort-Object @{Expression={ if ($_.name -match 'FULL') { 0 } else { 1 } }}, @{Expression={ -$_.size }} |
                    Select-Object -First 1
                if (-not $asset) {
                    $asset = $rel.assets | Where-Object { $_.name -match '\.zip$' } | Sort-Object @{Expression={ -$_.size }} | Select-Object -First 1
                }
                if ($asset) {
                    $zip = Join-Path $env:TEMP ('larp-libs-' + [guid]::NewGuid().ToString('N') + '.zip')
                    Invoke-DownloadWithProgress $asset.browser_download_url $zip $asset.name (Get-AssetSha $asset)
                    $stage = Join-Path $env:TEMP ('larp-libs-' + [guid]::NewGuid().ToString('N'))
                    Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force
                    $fsr = Get-ChildItem -LiteralPath $stage -Recurse -Directory -Filter 'fsr' -ErrorAction SilentlyContinue |
                        Where-Object { $_.Parent.Name -ieq 'bin' } | Select-Object -First 1
                    if ($fsr) {
                        $srcBin = $fsr.Parent.FullName
                        New-Item -ItemType Directory -Force -Path $cacheBin | Out-Null
                        foreach ($n in $names) {
                            $s = Join-Path $srcBin $n
                            if (Test-Path -LiteralPath $s) { Copy-Item -LiteralPath $s -Destination (Join-Path $cacheBin $n) -Recurse -Force }
                        }
                        Set-Content -LiteralPath (Join-Path $cache 'source.txt') -Value "$($rel.tag_name) $($asset.name)" -Encoding ASCII
                        Add-LogT 'log.libsReady' @($rel.tag_name, $asset.name)
                    } else {
                        Add-LogT 'log.libsNoFsr'
                    }
                    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
                    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
                }
            } catch { Add-LogT 'log.larpLibsFail' @($_.Exception.Message) }
        }
    }
    if (-not (Test-Path -LiteralPath $cacheFsr)) {
        $donorHome = Get-HomePath $script:cfg.builds.larp
        $donorBin = if ($donorHome) { Join-Path $donorHome 'bin' } else { '' }
        if ($donorBin -and (Test-Path -LiteralPath (Join-Path $donorBin 'fsr'))) {
            New-Item -ItemType Directory -Force -Path $cacheBin | Out-Null
            foreach ($n in $names) {
                $s = Join-Path $donorBin $n
                if (Test-Path -LiteralPath $s) { Copy-Item -LiteralPath $s -Destination (Join-Path $cacheBin $n) -Recurse -Force }
            }
        }
    }
    $copied = 0
    foreach ($n in $names) {
        $s = Join-Path $cacheBin $n
        $t = Join-Path $exeDir $n
        if (Test-Path -LiteralPath $s) {
            if (Test-Path -LiteralPath $t) { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
            Copy-Item -LiteralPath $s -Destination $t -Recurse -Force
            $copied++
        }
    }
    if ($copied -gt 0) { Add-LogT 'log.libsCopied' @($copied, $exeDir) }
}

function Import-Dlls {
    $b = Get-Build
    if (-not $b) { return }
    $exeName = ''
    try { $exeName = [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) } catch { }
    if ($b.process -ne 'larp' -and $exeName -ne 'larp') {
        Show-Notification (T 'app.title') ((T 'msg.dllNotLarp')) 'warning' 8
        return
    }
    if (-not $b.custom) {
        Show-Notification (T 'app.title') ((T 'msg.dllManaged')) 'info' 5
        return
    }
    if (Test-LarpRuntimeLibs $b) {
        Show-Notification (T 'app.title') ((T 'msg.dllAlready')) 'info' 5
        Update-Status
        return
    }
    Add-LogT 'log.importDlls' @($b.name)
    Sync-LarpRuntimeLibs $b
    $ok = Test-LarpRuntimeLibs $b
    Update-Status
    if ($ok) {
        $ui.TxtCustomStatus.Text = (T 'msg.dllImported')
        Show-Notification (T 'app.title') ((T 'msg.dllImported')) 'info' 5
    } else {
        Show-Notification (T 'app.title') ((T 'msg.dllImportFail')) 'warning' 8
    }
}

function Find-CustomExistingExe($dest, $manifestRel, $fallbackName) {
    if (-not $dest -or -not (Test-Path -LiteralPath $dest)) { return '' }
    $helper = '(?i)^(xtask|build|setup|unins|update|install|crash|report|helper|launcher|dxc|7z|ffmpeg|python|git|cargo|rustc|vcredist|dotnet|node)'
    $preferred = New-Object System.Collections.Generic.List[string]
    if ($fallbackName) { $preferred.Add([string]$fallbackName) }
    if ($manifestRel) {
        try {
            $mt = Get-Content -LiteralPath (Join-Path $dest $manifestRel) -Raw -ErrorAction SilentlyContinue
            if ($mt -match '(?m)^\s*name\s*=\s*"([^"]+)"') { $preferred.Add($Matches[1]) }
        } catch { }
    }
    foreach ($n in @('larp', 'victory', 'vodka', 'darner', 'minixs')) { $preferred.Add($n) }
    $dirs = @('target\release', 'target\x86_64-pc-windows-msvc\release', 'bin', '')
    $cands = @()
    foreach ($rel in $dirs) {
        $d = if ($rel) { Join-Path $dest $rel } else { $dest }
        if (-not (Test-Path -LiteralPath $d)) { continue }
        $cands += @(Get-ChildItem -LiteralPath $d -File -Filter '*.exe' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch $helper })
    }
    if ($cands.Count -eq 0) {
        $cands = @(Get-ChildItem -LiteralPath $dest -Recurse -File -Filter '*.exe' -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '(?i)\\target\\debug\\|\\node_modules\\|\\.git\\' -and $_.Name -notmatch $helper })
    }
    if ($cands.Count -eq 0) { return '' }
    foreach ($name in $preferred) {
        if (-not $name) { continue }
        $hit = $cands | Where-Object { $_.BaseName -ieq $name } | Sort-Object @{Expression={ -$_.Length }} | Select-Object -First 1
        if (-not $hit) { $hit = $cands | Where-Object { $_.BaseName -like ($name + '*') } | Sort-Object @{Expression={ -$_.Length }} | Select-Object -First 1 }
        if ($hit) { return $hit.FullName.Substring($dest.Length).TrimStart('\') }
    }
    $pick = $cands | Sort-Object @{Expression={ if ($_.Name -match '(?i)larp|victory|vodka|darner|minixs') { 0 } else { 1 } }}, @{Expression={ -$_.Length }} | Select-Object -First 1
    if ($pick) { return $pick.FullName.Substring($dest.Length).TrimStart('\') }
    return ''
}

function Add-CustomBuild {
    $url = ([string]$ui.TxtCustomUrl.Text).Trim()
    $radUrl = ConvertFrom-RadicleRepo $url
    $cloneUrl = $url
    $isRadicle = $false
    $hostNameCustom = ''
    if ($radUrl) {
        $gitBase = Get-RadicleGitBase $radUrl
        $cloneUrl = Get-RadicleGitUrl $radUrl
        if (-not $git -or -not $cloneUrl) {
            Show-Notification (T 'app.title') ((T 'msg.customUrlInvalid')) 'warning' 8
            return
        }
        $isRadicle = $true
        $owner = 'radicle'
        $repoName = $radUrl.Rid
        $radMeta = $null
        try { $radMeta = Get-RadicleRepoInfo $radUrl } catch { }
        if ($radMeta -and $radMeta.Name) { $repoName = [string]$radMeta.Name }
        $slug = Get-CustomSlug $repoName
    } else {
        if ($url -notmatch '^https://(github\.com|codefloe\.com)/([^/]+)/([^/#?]+?)(?:\.git)?/?$') {
            Show-Notification (T 'app.title') ((T 'msg.customUrlInvalid')) 'warning' 8
            return
        }
        $hostNameCustom = ([string]$Matches[1]).ToLowerInvariant()
        $owner = $Matches[2]
        $repoName = $Matches[3]
        if ($hostNameCustom -eq 'codefloe.com') { $cloneUrl = ($url.TrimEnd('/') -replace '\.git$', '') + '.git' }
        $slug = Get-CustomSlug $repoName
    }
    $dest = Join-Path $root "builds\custom\$slug"
    New-Item -ItemType Directory -Force -Path (Join-Path $root 'builds\custom') | Out-Null
    Add-LogT 'log.customCloning' @($(if ($isRadicle) { $radUrl.Rid } else { "$owner/$repoName" }))
    $ui.TxtCustomStatus.Text = (T 'msg.customCloning')
    $cloneOk = $false
    if ($git) {
        try {
            & $git clone --depth 1 --single-branch $cloneUrl $dest 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath (Join-Path $dest '.git'))) { $cloneOk = $true }
        } catch { }
    }
    if (-not $cloneOk) {
        if ($git) { Add-LogT 'msg.customZipFallback' } else { Add-LogT 'msg.customNoGitZip' }
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue }
        try {
            if ($isRadicle) { throw ('clone Radicle non riuscito: ' + $cloneUrl) }
            Expand-RepoArchive $url $dest
            $cloneOk = $true
        } catch {
            Add-LogT 'log.customCloneFail' @($_.Exception.Message)
            if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue }
            Show-Notification (T 'app.title') (((T 'msg.customCloneFail') + $_.Exception.Message)) 'error' 10
            return
        }
    }
    Add-LogT 'log.sourceReady' @($dest)
    $manifestRel = ''
    foreach ($rel in @('apps\victory\Cargo.toml', 'apps\larp\Cargo.toml', 'Cargo.toml')) {
        if (Test-Path -LiteralPath (Join-Path $dest $rel)) { $manifestRel = $rel; break }
    }
    $scriptProbe = ''
    $pkgName = ''
    if ($manifestRel) {
        try {
            $mt = Get-Content -LiteralPath (Join-Path $dest $manifestRel) -Raw
            if ($mt -match '(?m)^\s*name\s*=\s*"([^"]+)"') { $pkgName = $Matches[1] }
        } catch { }
    }
    $existingExe = Find-CustomExistingExe $dest $manifestRel $pkgName
    $exeRel = $existingExe
    if ($manifestRel -and -not $exeRel) {
        # Binario atteso dopo la compilazione: non chiedere un file che non esiste ancora.
        $fallbackName = if ($pkgName) { $pkgName } else { $repoName }
        $exeRel = "target\release\$fallbackName.exe"
    }
    if ($manifestRel -and -not $existingExe) {
        $tc = Test-CargoToolchain
        if (-not $tc.Ok) {
            if (-not (Install-Toolchain $tc.Why)) {
                Add-LogT 'msg.customToolchainFail'
                Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
                return
            }
        }
    }
    if (-not $exeRel) {
        if (-not $manifestRel) {
            $probe = [pscustomobject]@{
                name = $repoName; custom = $true; repoUrl = $url; repo = "builds\custom\$slug"
                manifest = ''; exe = ''; process = 'custom-probe'; home = "data\custom\$slug"
                cache = 'cache'; data = 'data'; buildInfo = "builds\custom\$slug\build-info.txt"
                launchMode = 'exe'; launchScript = ''; closeScript = ''; launchArgs = ''
                updateRepo = $(if ($isRadicle) { '' } else { "$owner/$repoName" }); cargoPackage = ''; translate = $false; warm = $false
                precompiled = $true; channel = 'stable'; gpuVendor = (Get-DetectedGpuVendor)
                gpuSwitch = $true; saveFamily = 'victory'; console = 'series-s'; assetFilter = ''
            }
            if ($isRadicle) { $probe | Add-Member -NotePropertyName radicleRepo -NotePropertyValue ([string]$radUrl.Raw) -Force }
            if (Install-CustomRelease $probe -Probe) {
                $exeRel = [string]$probe.exe
                $process = [string]$probe.process
            }
        }
        if (-not $exeRel) {
            $scriptProbe = Find-CustomLaunchScript ([pscustomobject]@{ repo = "builds\custom\$slug"; custom = $true })
        }
        if (-not $exeRel -and -not $scriptProbe) {
            Add-Type -AssemblyName System.Windows.Forms
            $dlg = New-Object System.Windows.Forms.OpenFileDialog
            $dlg.Title = T 'msg.customExePick'
            $dlg.Filter = (T 'dialog.executable') + '|*.exe'
            $dlg.InitialDirectory = $dest
            if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
                Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
                return
            }
            $exeRel = $dlg.FileName.Substring($dest.Length).TrimStart('\')
        }
    }
    $process = if ($exeRel) { [IO.Path]::GetFileNameWithoutExtension($exeRel) } else { $repoName }
    $scriptMode = (Test-Path -LiteralPath (Join-Path $dest 'scripts\play.ps1')) -and ($process -eq 'victory')
    $launchArgs = if ($process -eq 'larp') { 'run "{game}" --execute --console series-s' } elseif ($process -like 'victory*') { 'run "{game}"' } else { '' }
    $obj = [pscustomobject]@{
        name = $repoName
        custom = $true
        repoUrl = $url
        repo = "builds\custom\$slug"
        manifest = $manifestRel
        exe = $exeRel
        process = $process
        home = "data\custom\$slug"
        cache = 'cache'
        data = 'data'
        buildInfo = "builds\custom\$slug\build-info.txt"
        launchMode = if ($scriptMode) { 'script' } else { 'exe' }
        launchScript = if ($scriptMode) { Get-AvviaScriptRel } else { '' }
        closeScript = if ($scriptMode) { Get-ChiudiScriptRel } else { '' }
        launchArgs = if ($scriptMode) { '' } else { $launchArgs }
        updateRepo = $(if ($isRadicle) { '' } else { "$owner/$repoName" })
        cargoPackage = $manifestRel
        translate = $scriptMode
        warm = $scriptMode
        precompiled = ([bool]$existingExe -or (-not [bool]$manifestRel))
        channel = 'stable'
        gpuVendor = (Get-DetectedGpuVendor)
        gpuSwitch = $true
        saveFamily = if ($process -eq 'larp') { 'larp' } else { 'victory' }
        console = 'series-s'
    }
    if ($isRadicle) { $obj | Add-Member -NotePropertyName radicleRepo -NotePropertyValue ([string]$radUrl.Raw) -Force }
    elseif ($hostNameCustom -and $hostNameCustom -ne 'github.com') {
        $obj | Add-Member -NotePropertyName repoHost -NotePropertyValue $hostNameCustom -Force
        $obj | Add-Member -NotePropertyName releaseHost -NotePropertyValue $hostNameCustom -Force
    }
    $homeAbs = Join-Path $root $obj.home
    New-Item -ItemType Directory -Force -Path $homeAbs, (Join-Path $homeAbs 'cache'), (Join-Path $homeAbs 'data') | Out-Null
    $script:cfg.builds | Add-Member -NotePropertyName $slug -NotePropertyValue $obj -Force
    if ($obj.gpuVendor) { Add-LogT 'log.gpuAuto' @(([string]$obj.gpuVendor).ToUpperInvariant()) }
    Save-Config
    Update-CustomList
    Set-Build $slug
    try { Initialize-CustomBuild $obj } catch { }
    Add-LogT 'log.customAdded' @($repoName)
    $ui.TxtCustomUrl.Text = ''
    $ui.TxtCustomStatus.Text = (T 'msg.customAdded')
    if ($manifestRel -and -not $existingExe) {
        Compile-Selected
        Add-LogT 'msg.customCompile'
    } else {
        Add-LogT 'log.buildCustomReady' @('exe')
    }
    if ($process -eq 'larp') { Sync-LarpRuntimeLibs $obj }
}

function Add-CustomZip {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = T 'msg.customZipPick'
    $dlg.Filter = (T 'dialog.zip') + '|*.zip|' + (T 'dialog.allFiles') + '|*.*'
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $srcZip = $dlg.FileName
    $baseName = [IO.Path]::GetFileNameWithoutExtension($srcZip)
    $friendly = $baseName -replace '(?i)[-_](windows|linux|nvidia|amd|win)[-_]?(FULL|UPDATE)?$', ''
    $friendly = $friendly -replace '(?i)[-_](FULL|UPDATE)$', ''
    if (-not $friendly) { $friendly = $baseName }
    $slug = Get-CustomSlug $friendly
    $dest = Join-Path $root "builds\custom\$slug"
    New-Item -ItemType Directory -Force -Path (Join-Path $root 'builds\custom') | Out-Null
    $stage = Join-Path $env:TEMP ('spectre-zip-' + [guid]::NewGuid().ToString('N'))
    Add-LogT 'log.zipExtract' @($baseName)
    try {
        New-Item -ItemType Directory -Force -Path $stage | Out-Null
        Expand-Archive -LiteralPath $srcZip -DestinationPath $stage -Force
        $items = @(Get-ChildItem -LiteralPath $stage -Force -ErrorAction SilentlyContinue)
        $rootSrc = $stage
        $markers = @('Cargo.toml', 'bin\larp.exe', 'target\release\victory.exe', 'series-s.cmd', 'apps\victory\Cargo.toml')
        $hasDirect = $false
        foreach ($m in $markers) { if (Test-Path -LiteralPath (Join-Path $stage $m)) { $hasDirect = $true; break } }
        if (-not $hasDirect) {
            $cands = @()
            foreach ($dir in @(Get-ChildItem -LiteralPath $stage -Directory -Force -ErrorAction SilentlyContinue)) {
                foreach ($m in $markers) {
                    if (Test-Path -LiteralPath (Join-Path $dir.FullName $m)) { $cands += $dir; break }
                }
            }
            if ($cands.Count -eq 1) { $rootSrc = $cands[0].FullName }
        }
        New-Item -ItemType Directory -Force -Path $dest | Out-Null
        Get-ChildItem -LiteralPath $rootSrc -Force | ForEach-Object { Move-Item -LiteralPath $_.FullName -Destination (Join-Path $dest $_.Name) -Force }
    } catch {
        Add-LogT 'log.zipFail' @($_.Exception.Message)
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue }
        Show-Notification (T 'app.title') (((T 'msg.customCloneFail') + $_.Exception.Message)) 'error' 10
        return
    } finally {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
    $manifestRel = ''
    foreach ($rel in @('apps\victory\Cargo.toml', 'apps\larp\Cargo.toml', 'Cargo.toml')) {
        if (Test-Path -LiteralPath (Join-Path $dest $rel)) { $manifestRel = $rel; break }
    }
    $pkgName = ''
    if ($manifestRel) {
        try {
            $mt = Get-Content -LiteralPath (Join-Path $dest $manifestRel) -Raw
            if ($mt -match '(?m)^\s*name\s*=\s*"([^"]+)"') { $pkgName = $Matches[1] }
        } catch { }
    }
    $existingExe = Find-CustomExistingExe $dest $manifestRel $friendly
    $exeRel = $existingExe
    if ($manifestRel -and -not $exeRel) {
        $fallbackName = if ($pkgName) { $pkgName } else { $friendly }
        $exeRel = "target\release\$fallbackName.exe"
    }
    $scriptRel = ''
    if (-not $manifestRel -and -not $existingExe) {
        $scriptRel = Find-CustomLaunchScript ([pscustomobject]@{ repo = "builds\custom\$slug"; custom = $true })
        if (-not $scriptRel) {
            Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
            Show-Notification (T 'app.title') ((T 'msg.customZipInvalid')) 'warning' 8
            return
        }
    }
    if ($manifestRel -and -not $existingExe) {
        $tc = Test-CargoToolchain
        if (-not $tc.Ok) {
            if (-not (Install-Toolchain $tc.Why)) {
                Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
                Add-LogT 'msg.customToolchainFail'
                return
            }
        }
    }
    $process = if ($exeRel) { [IO.Path]::GetFileNameWithoutExtension($exeRel) } elseif ($scriptRel) { $slug } else { 'victory' }
    $scriptMode = (Test-Path -LiteralPath (Join-Path $dest 'scripts\play.ps1')) -and ($process -eq 'victory')
    $launchArgs = if ($process -eq 'larp') { 'run "{game}" --execute --console series-s' } else { 'run "{game}"' }
    $obj = [pscustomobject]@{
        name = $friendly
        custom = $true
        source = 'zip'
        repoUrl = ''
        repo = "builds\custom\$slug"
        manifest = $manifestRel
        exe = $exeRel
        process = $process
        home = "data\custom\$slug"
        cache = 'cache'
        data = 'data'
        buildInfo = "builds\custom\$slug\build-info.txt"
        launchMode = if ($scriptMode) { 'script' } else { 'exe' }
        launchScript = if ($scriptMode) { Get-AvviaScriptRel } else { '' }
        closeScript = if ($scriptMode) { Get-ChiudiScriptRel } else { '' }
        launchArgs = if ($scriptMode) { '' } else { $launchArgs }
        updateRepo = ''
        cargoPackage = $manifestRel
        translate = $scriptMode
        warm = $scriptMode
        precompiled = ([bool]$existingExe -or (-not [bool]$manifestRel))
        channel = 'stable'
        gpuVendor = (Get-DetectedGpuVendor)
        gpuSwitch = $true
        saveFamily = if ($process -eq 'larp') { 'larp' } else { 'victory' }
        console = 'series-s'
    }
    $homeAbs = Join-Path $root $obj.home
    New-Item -ItemType Directory -Force -Path $homeAbs, (Join-Path $homeAbs 'cache'), (Join-Path $homeAbs 'data') | Out-Null
    $script:cfg.builds | Add-Member -NotePropertyName $slug -NotePropertyValue $obj -Force
    if ($obj.gpuVendor) { Add-LogT 'log.gpuAuto' @(([string]$obj.gpuVendor).ToUpperInvariant()) }
    Save-Config
    Update-CustomList
    Set-Build $slug
    try { Initialize-CustomBuild $obj } catch { }
    Add-LogT 'log.customAdded' @("$friendly (ZIP)")
    $ui.TxtCustomStatus.Text = (T 'msg.customAdded')
    if ($process -eq 'larp') { Sync-LarpRuntimeLibs $obj }
    if ($manifestRel -and -not $existingExe) {
        Compile-Selected
        Add-LogT 'msg.customCompile'
    } else {
        Add-LogT 'log.buildCustomReady' @('ZIP')
    }
}

function Select-CustomExe {
    $item = $ui.LstCustomBuilds.SelectedItem
    $id = if ($item -and $item.Tag) { [string]$item.Tag } else { [string]$script:buildId }
    $b = $script:cfg.builds.$id
    if (-not $b -or -not $b.custom) { Add-LogT 'msg.customNoCustom'; return }
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = T 'msg.customExePick'
    $dlg.Filter = (T 'dialog.executable') + '|*.exe'
    $dlg.InitialDirectory = (Get-RepoPath $b)
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $repo = Get-RepoPath $b
    $rel = $dlg.FileName.Substring($repo.Length).TrimStart('\')
    $b.exe = $rel
    $b.process = [IO.Path]::GetFileNameWithoutExtension($rel)
    if ((Test-Path -LiteralPath (Join-Path $repo 'scripts\play.ps1')) -and $b.process -eq 'victory') {
        $b.launchMode = 'script'
        $b.launchScript = Get-AvviaScriptRel
        $b.closeScript = Get-ChiudiScriptRel
        $b.translate = $true
        $b.warm = $true
    } else {
        $b.launchMode = 'exe'
        $b.launchScript = ''
        $b.closeScript = ''
        $b.translate = $false
        $b.warm = $false
        $b.launchArgs = if ($b.process -eq 'larp') { 'run "{game}" --execute --console series-s' } else { 'run "{game}"' }
    }
    Save-Config
    Update-CustomList
    Update-Status
    Add-LogT 'log.customExeSet' @($rel)
}

function Remove-CustomBuild {
    $item = $ui.LstCustomBuilds.SelectedItem
    $id = if ($item -and $item.Tag) { [string]$item.Tag } else { [string]$script:buildId }
    $b = $script:cfg.builds.$id
    if (-not $b -or -not $b.custom) { Add-LogT 'msg.customNoCustom'; return }
    $ans = Show-Confirm (T 'app.title') ((T 'msg.customDeleteConfirm') -f $b.name)
    if ($ans -ne 'Yes') { return }
    $repo = Get-RepoPath $b
    $homePath = Get-HomePath $b
    $script:cfg.builds.PSObject.Properties.Remove($id)
    Save-Config
    # Rimuove il sorgente/build e la cache (shader, pipeline, immagini).
    # I salvataggi (data) e i backup restano.
    if ($repo -and (Test-Path -LiteralPath $repo)) { Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue }
    if ($homePath) {
        foreach ($d in @('cache')) {
            $p = Join-Path $homePath $d
            if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
    Add-LogT 'log.customDeleted' @($b.name)
    if ($script:buildId -eq $id) { Set-Build 'larpcity' } else { Update-CustomList; Update-Status }
}

function Test-GameDir([string]$dir) {
    if (-not $dir) { return $false }
    if (-not (Test-Path -LiteralPath $dir)) { return $false }
    return (Test-Path -LiteralPath (Join-Path $dir 'game_scarlett_master.exe'))
}
function Select-GameDir {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = T 'settings.pick'
    $dlg.ShowNewFolderButton = $false
    if ($script:cfg.gameDir -and (Test-Path -LiteralPath ([string]$script:cfg.gameDir))) {
        $dlg.SelectedPath = [string]$script:cfg.gameDir
    } else {
        $dlg.SelectedPath = [Environment]::GetFolderPath('Desktop')
    }
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        if (-not (Test-GameDir $dlg.SelectedPath)) {
            Show-Notification (T 'app.title') ((T 'settings.invalid')) 'warning' 8
            return $false
        }
        $script:cfg.gameDir = $dlg.SelectedPath
        Save-Config
        Update-Status
        Add-LogT 'settings.saved'
        return $true
    }
    return $false
}
function Select-BcpackPath {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = T 'settings.bcpackPick'
    $dlg.Filter = 'BCPack|*.bct;*.bcpack;*.bin|' + (T 'dialog.allFiles') + '|*.*'
    if ($script:cfg.bcpackPath -and (Test-Path -LiteralPath ([string]$script:cfg.bcpackPath))) {
        $dlg.InitialDirectory = Split-Path -Parent ([string]$script:cfg.bcpackPath)
    }
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $script:cfg | Add-Member -NotePropertyName bcpackPath -NotePropertyValue $dlg.FileName -Force
        Save-Config
        Update-Status
        Add-LogT 'log.bcpackPath' @($dlg.FileName)
    }
}

function Write-TelemetryLayout {
    try {
        $pos = [string]$script:cfg.telemetryPosition
        if (-not $pos) { $pos = 'bottom-right' }
        $sc = [double]$script:cfg.telemetryScale
        if ($sc -le 0) { $sc = 1.0 }
        $telFlag = if ($script:cfg.telemetryEnabled -ne $false) { '1' } else { '0' }
        $spFlag = if ($script:cfg.speedometerEnabled -ne $false) { '1' } else { '0' }
        $unit = if ([string]$script:cfg.speedometerUnit -eq 'mph') { 'mph' } else { 'kmh' }
        $ovLang = if ([string]$script:cfg.language -eq 'en') { 'en' } else { 'it' }
        $path = Join-Path $env:TEMP 'spectre-telemetry-overlay.txt'
        @("position=$pos", "scale=$sc", "telemetry=$telFlag", "speedometer=$spFlag", "speedunit=$unit", "lang=$ovLang") | Set-Content -LiteralPath $path -Encoding ASCII
    } catch { }
}

function Get-SpeedometerDataPath($b) {
    try {
        $scriptDir = Get-SpectreScriptDir $b
        if (-not $scriptDir) {
            $exeDir = Split-Path -Parent (Get-ExePath $b)
            if (-not $exeDir) { return '' }
            $scriptDir = Join-Path $exeDir 'scripts'
        }
        return (Join-Path $scriptDir '.data\spectre_menu.json')
    } catch { return '' }
}

function Start-TelemetryOverlay($b) {
    if (-not $b) { return }
    $telOn = ($script:cfg.telemetryEnabled -ne $false)
    $spOn = ($script:cfg.speedometerEnabled -ne $false)
    if (-not $telOn -and -not $spOn) { return }
    $telProc = [string]$b.process
    if (-not $telProc) { try { $telProc = [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) } catch { } }
    if (-not $telProc) { return }
    $tel = Join-Path $root 'TELEMETRY.ps1'
    if (-not (Test-Path -LiteralPath $tel)) { return }
    $settingsPath = ''
    try {
        $profiles = Get-ProfileDirs (Get-SavesDataDir $b)
        if ($profiles.Count -gt 0) {
            $prof = $profiles | Sort-Object LastWriteTime -Descending | Select-Object -First 1
            $settingsPath = Join-Path $prof.FullName 'settings.ini'
        }
    } catch { }
    $logPath = ''
    foreach ($cand in @(
        (Join-Path (Get-HomePath $b) 'logs\play.log'),
        (Join-Path (Get-RepoPath $b) 'logs\play.log')
    )) {
        if ($cand -and (Test-Path -LiteralPath $cand)) { $logPath = $cand; break }
    }
    $pos = [string]$script:cfg.telemetryPosition
    if (-not $pos) { $pos = 'bottom-right' }
    $sc = [double]$script:cfg.telemetryScale
    if ($sc -le 0) { $sc = 1.0 }
    $unit = if ([string]$script:cfg.speedometerUnit -eq 'mph') { 'mph' } else { 'kmh' }
    $ovLang = if ([string]$script:cfg.language -eq 'en') { 'en' } else { 'it' }
    $telFlag = if ($telOn) { 1 } else { 0 }
    $spFlag = if ($spOn) { 1 } else { 0 }
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$tel`" -ProcessName $telProc"
    if ($settingsPath) { $argLine += " -SettingsPath `"$settingsPath`"" }
    if ($logPath) { $argLine += " -LogPath `"$logPath`"" }
    $argLine += " -Position `"$pos`" -Scale $sc -TelemetryEnabled $telFlag -Speedometer $spFlag -SpeedUnit $unit -Lang $ovLang"
    $speedPath = Get-SpeedometerDataPath $b
    if ($speedPath) { $argLine += " -SpeedPath `"$speedPath`"" }
    Write-TelemetryLayout
    Start-HiddenPowerShell $argLine | Out-Null
}

function Save-GameSettings {
    $p = ([string]$ui.TxtGamePath.Text).Trim().Trim('"')
    if (-not (Test-GameDir $p)) {
        Show-Notification (T 'app.title') ((T 'settings.invalid')) 'warning' 8
        return
    }
    $bc = ([string]$ui.TxtBcpackPath.Text).Trim().Trim('"')
    if ($bc -and -not (Test-Path -LiteralPath $bc)) {
        Show-Notification (T 'app.title') ((T 'settings.bcpackLabel') + ': ' + (T 'settings.invalid')) 'warning' 8
        return
    }
    $script:cfg.gameDir = $p
    $script:cfg | Add-Member -NotePropertyName bcpackPath -NotePropertyValue $bc -Force
    if ($ui.ChkTelemetry) { $script:cfg | Add-Member -NotePropertyName telemetryEnabled -NotePropertyValue ([bool]$ui.ChkTelemetry.IsChecked) -Force }
    if ($ui.CmbTelemetryPos -and $ui.CmbTelemetryPos.SelectedIndex -ge 0) {
        $posList = @('top-center', 'top-left', 'top-right', 'bottom-center', 'bottom-left', 'bottom-right')
        $script:cfg | Add-Member -NotePropertyName telemetryPosition -NotePropertyValue $posList[$ui.CmbTelemetryPos.SelectedIndex] -Force
    }
    if ($ui.CmbTelemetryScale -and $ui.CmbTelemetryScale.SelectedIndex -ge 0) {
        $scaleList = @(0.8, 1.0, 1.25, 1.5)
        $script:cfg | Add-Member -NotePropertyName telemetryScale -NotePropertyValue $scaleList[$ui.CmbTelemetryScale.SelectedIndex] -Force
    }
    if ($ui.ChkSpeedometer) { $script:cfg | Add-Member -NotePropertyName speedometerEnabled -NotePropertyValue ([bool]$ui.ChkSpeedometer.IsChecked) -Force }
    if ($ui.CmbSpeedUnit -and $ui.CmbSpeedUnit.SelectedIndex -ge 0) {
        $speedUnits = @('kmh', 'mph')
        $sui = [Math]::Min([Math]::Max($ui.CmbSpeedUnit.SelectedIndex, 0), 1)
        $script:cfg | Add-Member -NotePropertyName speedometerUnit -NotePropertyValue $speedUnits[$sui] -Force
    }
    Save-Config
    Write-TelemetryLayout
    try { Repair-ModMenuIfNeeded (Get-Build) } catch { }
    try { Update-ModMenuState } catch { }
    Update-Status
    Add-LogT 'settings.saved'
}
function Ensure-GameDir {
    if (Test-GameDir ([string]$script:cfg.gameDir)) { return }
    Add-LogT 'msg.selectGame'
    Show-Notification (T 'app.title') ((T 'msg.selectGame')) 'info' 5
    if (-not (Select-GameDir)) {
        Show-Page 'settings'
        Add-LogT 'msg.gameMissing'
    }
}

function Backup-Saves($b) {
    $homePath = Get-HomePath $b
    if (-not $homePath) { return }
    $data = Join-Path $homePath $b.data
    if (-not (Test-Path -LiteralPath $data)) { Add-LogT 'log.savesMissing' @($data); return }
    $bk = Join-Path $homePath 'backups'
    New-Item -ItemType Directory -Force -Path $bk | Out-Null
    $dest = Join-Path $bk ('data-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    Copy-Item -LiteralPath $data -Destination $dest -Recurse -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath $bk -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -Skip 10 | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

# ----- Salvataggi: import / export -----
function Get-SavesDataDir($b) {
    $homePath = Get-HomePath $b
    if (-not $homePath) { return '' }
    return (Join-Path $homePath $b.data)
}

function Get-ProfileDirs([string]$dataDir) {
    if (-not $dataDir -or -not (Test-Path -LiteralPath $dataDir)) { return @() }
    return @(Get-ChildItem -LiteralPath $dataDir -Directory -Force -ErrorAction SilentlyContinue |
        Where-Object {
            (Test-Path -LiteralPath (Join-Path $_.FullName 'saves')) -or
            (Test-Path -LiteralPath (Join-Path $_.FullName 'saves-backup')) -or
            (Test-Path -LiteralPath (Join-Path $_.FullName 'storage')) -or
            (Test-Path -LiteralPath (Join-Path $_.FullName 'settings.ini'))
        })
}

function Get-ProfileIdFromSaves([string]$savesPath) {
    if (-not $savesPath -or -not (Test-Path -LiteralPath $savesPath)) { return '' }
    $guids = @(Get-ChildItem -LiteralPath $savesPath -Directory -Recurse -Depth 3 -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-0000([0-9a-fA-F]{8})$' })
    foreach ($g in $guids) {
        if ($g.Name -match '0000([0-9a-fA-F]{8})$') { return $Matches[1].ToUpperInvariant() }
    }
    return ''
}

function Resolve-TargetProfile($b, [string]$sourceProfileName, [string]$sourceProfileId) {
    $data = Get-SavesDataDir $b
    if (-not $data) { return '' }
    if (-not (Test-Path -LiteralPath $data)) { New-Item -ItemType Directory -Force -Path $data | Out-Null }
    $profiles = Get-ProfileDirs $data
    foreach ($cand in @($sourceProfileName, $sourceProfileId)) {
        if ($cand) {
            $match = $profiles | Where-Object { $_.Name -ieq $cand } | Select-Object -First 1
            if ($match) { return $match.FullName }
        }
    }
    if ($profiles.Count -eq 1) { return $profiles[0].FullName }
    if ($profiles.Count -gt 1) {
        $withSaves = @($profiles | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'saves') })
        if ($withSaves.Count -gt 0) { return ($withSaves | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName }
        return ($profiles | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName
    }
    $name = ''
    if ($sourceProfileId -and $sourceProfileId -match '^[0-9A-Fa-f]{8}$') { $name = $sourceProfileId.ToUpperInvariant() }
    elseif ($sourceProfileName -and $sourceProfileName -notlike 'spectre-saves-*' -and $sourceProfileName -notmatch '^[0-9a-fA-F]{32}$') { $name = $sourceProfileName }
    if (-not $name) { return '' }
    $p = Join-Path $data $name
    New-Item -ItemType Directory -Force -Path $p | Out-Null
    return $p
}

function Find-SavesSource([string]$path) {
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $null }
    $item = Get-Item -LiteralPath $path
    if (-not $item.PSIsContainer) { return $null }
    $savesDir = ''
    if ($item.Name -ieq 'saves') {
        $savesDir = $path
    } else {
        $direct = Join-Path $path 'saves'
        if (Test-Path -LiteralPath $direct) {
            $savesDir = $direct
        } else {
            $cands = @(Get-ChildItem -LiteralPath $path -Directory -Recurse -Depth 4 -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -ieq 'saves' })
            if ($cands.Count -gt 0) {
                $savesDir = ($cands | Sort-Object { ($_.FullName.Split('\').Count) } | Select-Object -First 1).FullName
            }
        }
    }
    if (-not $savesDir) {
        $sub = @(Get-ChildItem -LiteralPath $path -Directory -Force -ErrorAction SilentlyContinue)
        if ($sub.Count -gt 0) { $savesDir = $path } else { return $null }
    }
    $parent = Split-Path -Leaf (Split-Path -Parent $savesDir)
    if ($parent -like 'spectre-saves-*' -or $parent -match '^[0-9a-fA-F]{32}$') { $parent = '' }
    if ($item.Name -ieq 'saves') { $parent = Split-Path -Leaf (Split-Path -Parent $path) }
    $profileId = Get-ProfileIdFromSaves $savesDir
    $profileDir = Split-Path -Parent $savesDir
    if ($item.Name -ieq 'saves') { $profileDir = Split-Path -Parent $path }
    $storage = Join-Path $profileDir 'storage'
    if (-not (Test-Path -LiteralPath $storage)) { $storage = '' }
    return @{ Profile = $parent; ProfileId = $profileId; Saves = $savesDir; ProfileDir = $profileDir; Storage = $storage }
}

function Backup-SavesFolder($b, [string]$profileDir) {
    $src = Join-Path $profileDir 'saves'
    if (-not (Test-Path -LiteralPath $src)) { return }
    $homePath = Get-HomePath $b
    if (-not $homePath) { return }
    $bk = Join-Path $homePath 'backups'
    New-Item -ItemType Directory -Force -Path $bk | Out-Null
    $dest = Join-Path $bk ('saves-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    Copy-Item -LiteralPath $src -Destination $dest -Recurse -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath $bk -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'saves-*' } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -Skip 10 |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

function Get-BuildSaveFamily($b) {
    if (-not $b) { return 'larp' }
    $f = [string]$b.saveFamily
    if ($f) { return $f }
    if ($b.custom) {
        $exeName = ''
        try { $exeName = [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) } catch { }
        $eng = Get-CustomEngine $b
        if ($eng -eq 'larp' -or $b.process -eq 'larp' -or $exeName -eq 'larp') { return 'larp' }
        return 'victory'
    }
    if (@('larpamd', 'larpcity', 'minixs', 'vodka') -contains [string]$b.installer) { return 'larp' }
    return 'victory'
}

function Get-SaveProfileForBuild($b) {
    $data = Get-SavesDataDir $b
    if (-not $data -or -not (Test-Path -LiteralPath $data)) { return $null }
    $profiles = @(Get-ProfileDirs $data)
    if ($profiles.Count -eq 0) { return $null }
    $withSaves = @($profiles | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'saves') })
    if ($withSaves.Count -gt 0) { return ($withSaves | Sort-Object LastWriteTime -Descending | Select-Object -First 1) }
    return ($profiles | Sort-Object LastWriteTime -Descending | Select-Object -First 1)
}

function Copy-SaveTreeIfNewer([string]$source, [string]$dest, [ref]$counter) {
    if (-not (Test-Path -LiteralPath $source)) { return }
    try { New-Item -ItemType Directory -Force -Path $dest | Out-Null } catch { return }
    $files = @()
    try { $files = @(Get-ChildItem -LiteralPath $source -Recurse -File -Force -ErrorAction SilentlyContinue) } catch { return }
    foreach ($f in $files) {
        try {
            if (-not (Test-Path -LiteralPath $f.FullName -PathType Leaf)) { continue }
            $rel = $f.FullName.Substring($source.Length).TrimStart('\')
            if (-not $rel) { continue }
            $target = Join-Path $dest $rel
            $tdir = Split-Path -Parent $target
            if ($tdir -and -not (Test-Path -LiteralPath $tdir)) { New-Item -ItemType Directory -Force -Path $tdir | Out-Null }
            $copy = $false
            if (-not (Test-Path -LiteralPath $target)) { $copy = $true }
            else {
                $ti = Get-Item -LiteralPath $target -ErrorAction SilentlyContinue
                if ($ti -and ($f.LastWriteTimeUtc -gt $ti.LastWriteTimeUtc -or ($f.LastWriteTimeUtc -eq $ti.LastWriteTimeUtc -and $f.Length -ne $ti.Length))) { $copy = $true }
            }
            if ($copy) {
                Copy-Item -LiteralPath $f.FullName -Destination $target -Force -ErrorAction Stop
                $counter.Value = [int]$counter.Value + 1
            }
        } catch { }
    }
}

function Sync-FamilySaves($target) {
    if (-not $target) { return 0 }
    # Do not copy saves while a game build is running: save files can be rewritten or removed mid-sync.
    try {
        $procNames = @($script:cfg.builds.PSObject.Properties | ForEach-Object { [string]$_.Value.process } | Where-Object { $_ } | Sort-Object -Unique)
        foreach ($pn in $procNames) {
            if (Get-Process -Name $pn -ErrorAction SilentlyContinue) { return 0 }
        }
    } catch { }
    $family = 'shared'
    $vault = Join-Path $root 'saves-vault\shared'
    $vaultProfile = Join-Path $vault 'profile'
    $newest = $null
    $newestTime = [DateTime]::MinValue
    foreach ($prop in @($script:cfg.builds.PSObject.Properties)) {
        $cand = $prop.Value
        if (-not $cand.home) { continue }
        $profile = Get-SaveProfileForBuild $cand
        if (-not $profile) { continue }
        $saveDir = Join-Path $profile.FullName 'saves'
        if (-not (Test-Path -LiteralPath $saveDir)) { continue }
        $files = @(Get-ChildItem -LiteralPath $saveDir -Recurse -File -Force -ErrorAction SilentlyContinue)
        if ($files.Count -eq 0) { continue }
        $max = ($files | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1).LastWriteTimeUtc
        if ($max -gt $newestTime) { $newestTime = $max; $newest = $profile }
    }
    $copied = 0
    foreach ($prop in @($script:cfg.builds.PSObject.Properties)) {
        $cand = $prop.Value
        if (-not $cand.home) { continue }
        $profile = Get-SaveProfileForBuild $cand
        if (-not $profile) { continue }
        $ref = [ref]$copied
        Copy-SaveTreeIfNewer (Join-Path $profile.FullName 'saves') (Join-Path $vaultProfile 'saves') $ref
        Copy-SaveTreeIfNewer (Join-Path $profile.FullName 'storage') (Join-Path $vaultProfile 'storage') $ref
    }
    foreach ($prop in @($script:cfg.builds.PSObject.Properties)) {
        $cand = $prop.Value
        if (-not $cand.home) { continue }
        $targetProfile = Get-SaveProfileForBuild $cand
        if (-not $targetProfile) {
            $exe = Get-ExePath $cand
            if (-not (Test-Path -LiteralPath $exe)) { continue }
            $data = Get-SavesDataDir $cand
            if (-not $data -or -not $newest) { continue }
            $targetProfile = New-Object System.IO.DirectoryInfo (Join-Path $data $newest.Name)
            New-Item -ItemType Directory -Force -Path $targetProfile.FullName | Out-Null
        }
        if ($targetProfile -and (Test-Path -LiteralPath $vaultProfile)) {
            $ref = [ref]$copied
            Copy-SaveTreeIfNewer (Join-Path $vaultProfile 'saves') (Join-Path $targetProfile.FullName 'saves') $ref
            Copy-SaveTreeIfNewer (Join-Path $vaultProfile 'storage') (Join-Path $targetProfile.FullName 'storage') $ref
        }
    }
    if ($copied -gt 0) { Add-LogT 'log.savesSync' @($copied, (T 'saves.scopeAll')) }
    return [int]$copied
}

function Sync-SavesFromSource($b) {
    if (-not $b -or -not $b.savesFrom) { return }
    $srcProp = $script:cfg.builds.PSObject.Properties[[string]$b.savesFrom]
    if (-not $srcProp) { return }
    $src = $srcProp.Value
    $srcData = Get-SavesDataDir $src
    $dstData = Get-SavesDataDir $b
    if (-not $srcData -or -not $dstData) { return }
    if (-not (Test-Path -LiteralPath $srcData) -or -not (Test-Path -LiteralPath $dstData)) { return }
    $srcProfiles = @(Get-ProfileDirs $srcData | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'saves') })
    if ($srcProfiles.Count -eq 0) { return }
    $srcProf = $srcProfiles | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $srcSaves = Join-Path $srcProf.FullName 'saves'
    $srcCount = @(Get-ChildItem -LiteralPath $srcSaves -Recurse -File -Force -ErrorAction SilentlyContinue).Count
    if ($srcCount -eq 0) { return }
    $dstProf = $null
    $dstProfiles = @(Get-ProfileDirs $dstData)
    $match = $dstProfiles | Where-Object { $_.Name -ieq $srcProf.Name } | Select-Object -First 1
    if ($match) { $dstProf = $match.FullName }
    elseif ($dstProfiles.Count -gt 0) { $dstProf = ($dstProfiles | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName }
    else { $dstProf = Join-Path $dstData $srcProf.Name; New-Item -ItemType Directory -Force -Path $dstProf | Out-Null }
    $dstSaves = Join-Path $dstProf 'saves'
    $dstCount = @(Get-ChildItem -LiteralPath $dstSaves -Recurse -File -Force -ErrorAction SilentlyContinue).Count
    if ($dstCount -gt 0) { return }
    if (Test-Path -LiteralPath $dstSaves) { Remove-Item -LiteralPath $dstSaves -Recurse -Force -ErrorAction SilentlyContinue }
    Copy-Item -LiteralPath $srcSaves -Destination $dstSaves -Recurse -Force
    $srcStorage = Join-Path $srcProf.FullName 'storage'
    $dstStorage = Join-Path $dstProf 'storage'
    if (Test-Path -LiteralPath $srcStorage) {
        if (Test-Path -LiteralPath $dstStorage) { Remove-Item -LiteralPath $dstStorage -Recurse -Force -ErrorAction SilentlyContinue }
        Copy-Item -LiteralPath $srcStorage -Destination $dstStorage -Recurse -Force
    }
    Add-LogT 'msg.savesSynced' @($b.name, $src.name)
}

function Get-SaveSummary($b) {
    $data = Get-SavesDataDir $b
    if (-not $data -or -not (Test-Path -LiteralPath $data)) { return $null }
    $profiles = @(Get-ProfileDirs $data)
    if ($profiles.Count -eq 0) { return $null }
    $prof = $profiles | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $savesRoot = Join-Path $prof.FullName 'saves'
    $files = @(Get-ChildItem -LiteralPath $savesRoot -Recurse -File -Force -ErrorAction SilentlyContinue)
    if ($files.Count -eq 0) { return $null }
    $sarc = @($files | Where-Object { $_.Name -eq '0' -and $_.FullName -match 'SARC\d+' } | Sort-Object LastWriteTime -Descending)
    $mission = ''
    if ($sarc.Count -gt 0) {
        try {
            $bytes = [IO.File]::ReadAllBytes($sarc[0].FullName)
            if ($bytes.Length -gt 0x26) {
                $sb = New-Object System.Text.StringBuilder
                for ($i = 0x28; $i -lt $bytes.Length - 1; $i += 2) {
                    $c = [BitConverter]::ToUInt16($bytes, $i)
                    if ($c -eq 0) { break }
                    if (($c -ge 32 -and $c -le 126) -or ($c -ge 0x00A0 -and $c -le 0x024F)) { [void]$sb.Append([char]$c) } else { break }
                }
                $mission = $sb.ToString().Trim()
            }
        } catch { }
    }
    $last = $files | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $size = [math]::Round((($files | Measure-Object Length -Sum).Sum) / 1MB, 1)
    return [pscustomobject]@{ Mission = $mission; LastWrite = $last.LastWriteTime; Slots = $sarc.Count; SizeMB = $size; Profile = $prof.Name }
}

function Set-SaveAvatars {
    $pairs = @(
        @{ Ellipse = $ui.ImgJason; Fallback = $ui.TxtAvatarJason; File = 'avatar-jason.png' },
        @{ Ellipse = $ui.ImgLucia; Fallback = $ui.TxtAvatarLucia; File = 'avatar-lucia.png' }
    )
    foreach ($p in $pairs) {
        if (-not $p.Ellipse) { continue }
        $path = Join-Path $root ('assets\' + $p.File)
        if (-not (Test-Path -LiteralPath $path)) { continue }
        try {
            $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
            $bmp.BeginInit()
            $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
            $bmp.UriSource = [Uri]::new($path)
            $bmp.EndInit()
            $bmp.Freeze()
            $brush = New-Object System.Windows.Media.ImageBrush($bmp)
            $brush.Stretch = [System.Windows.Media.Stretch]::UniformToFill
            $p.Ellipse.Fill = $brush
            if ($p.Fallback) { $p.Fallback.Visibility = 'Collapsed' }
        } catch { }
    }
}

function Refresh-SaveSummary {
    if (-not $ui.TxtSaveMission) { return }
    $s = Get-SaveSummary (Get-Build)
    if (-not $s) {
        $ui.TxtSaveMission.Text = T 'saves.noSaves'
        $ui.TxtSaveTime.Text = ''
        return
    }
    $ui.TxtSaveMission.Text = if ($s.Mission) { $s.Mission } else { $s.Profile }
    $ui.TxtSaveTime.Text = (T 'saves.lastSave') + ': ' + $s.LastWrite.ToString('dd/MM/yyyy HH:mm') + '  |  ' + (T 'saves.slots') + ': ' + $s.Slots + '  |  ' + $s.SizeMB + ' MB'
}

function Start-QuickSetup {
    $vendor = ''
    $gpuName = ''
    try {
        $vc = Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -and $_.Name -notmatch 'Microsoft Basic|Remote|Parsec|Virtual' } |
            Select-Object -First 1
        if ($vc) {
            $gpuName = [string]$vc.Name
            if ($gpuName -match '(?i)NVIDIA') { $vendor = 'nvidia' }
            elseif ($gpuName -match '(?i)AMD|Radeon') { $vendor = 'amd' }
        }
    } catch { }
    $wantIds = if ($vendor -eq 'nvidia') { @('vodka', 'larpcity', 'vodkardna', 'larp', 'bogdy') }
               elseif ($vendor -eq 'amd') { @('vodkardna', 'larpcity', 'larp', 'vodka', 'bogdy') }
               else { @('larpcity', 'vodkardna', 'vodka', 'larp', 'bogdy') }
    $chosenId = ''
    foreach ($id in $wantIds) {
        $cand = $script:cfg.builds.PSObject.Properties[$id]
        if ($cand -and $cand.Value -and -not $cand.Value.custom) { $chosenId = $id; break }
    }
    if (-not $chosenId) {
        foreach ($prop in @($script:cfg.builds.PSObject.Properties)) {
            if ($prop.Value -and -not $prop.Value.custom) { $chosenId = [string]$prop.Name; break }
        }
    }
    if (-not $chosenId) {
        foreach ($prop in @($script:cfg.builds.PSObject.Properties)) {
            if ($prop.Value) { $chosenId = [string]$prop.Name; break }
        }
    }
    $b = if ($chosenId) { $script:cfg.builds.$chosenId } else { $null }
    if ($b -and $chosenId -eq 'larpcity' -and $vendor) {
        $b | Add-Member -NotePropertyName gpuVendor -NotePropertyValue $vendor -Force
        if ($vendor -eq 'nvidia') {
            $b.repo = 'run-larpcity-nvidia'; $b.runtime = 'run-larpcity-nvidia'; $b.home = 'run-larpcity-nvidia'
            $b.buildInfo = 'build-info-larpcity-nvidia.txt'; $b.assetFilter = 'windows-nvidia'
        } else {
            $b.repo = 'run-larpcity'; $b.runtime = 'run-larpcity'; $b.home = 'run-larpcity'
            $b.buildInfo = 'build-info-larpcity.txt'; $b.assetFilter = 'windows-amd'
        }
        Save-Config
    }
    if (-not $b) {
        Show-Notification (T 'app.title') (T 'msg.noBuildsAvailable') 'warning' 10
        return
    }
    $bc = [string]$script:cfg.bcpackPath
    if (-not $bc) {
        $game = [string]$script:cfg.gameDir
        if ($game -and (Test-Path -LiteralPath $game)) {
            try {
                $dirs = @($game)
                $dirs += @(Get-ChildItem -LiteralPath $game -Directory -Force -ErrorAction SilentlyContinue | Select-Object -First 30 | ForEach-Object { $_.FullName })
                $cand = $null
                foreach ($d in $dirs) {
                    $hit = Get-ChildItem -LiteralPath $d -File -Force -ErrorAction SilentlyContinue |
                        Where-Object { $_.Extension -in @('.bct', '.bcpack') -or $_.Name -match '(?i)bcpack' } |
                        Sort-Object Length -Descending | Select-Object -First 1
                    if ($hit) { $cand = $hit; break }
                }
                if ($cand) {
                    $script:cfg | Add-Member -NotePropertyName bcpackPath -NotePropertyValue $cand.FullName -Force
                    Save-Config
                    $bc = $cand.FullName
                }
            } catch { }
        }
    }
    if ($b) { Set-Build $chosenId }
    Update-DefaultBuildList
    Update-Status
    try { Refresh-LaunchOptions } catch { }
    try { Refresh-SaveSummary } catch { }
    $vendorText = if ($vendor) { $vendor.ToUpperInvariant() } else { T 'msg.gpuUnknown' }
    $bcText = if ($bc) { T 'msg.quickSetupBcpackFound' } else { T 'msg.quickSetupBcpackNotSet' }
    Add-LogT 'log.setup' @($b.name, $vendorText, $bcText)
    Show-Notification (T 'app.title') ((T 'msg.quickSetupDone') -f $vendorText, $bcText) 'success' 8
    if ($b -and -not (Test-Path -LiteralPath (Get-ExePath $b))) {
        $ans = Show-Confirm (T 'app.title') ((T 'msg.quickSetupInstall') -f $b.name)
        if ($ans -eq 'Yes') { Prepare-Selected }
    }
}

function Refresh-BackupList {
    if (-not $ui.CmbBackup) { return }
    $b = Get-Build
    $homePath = Get-HomePath $b
    $ui.CmbBackup.Items.Clear()
    if (-not $homePath) { return }
    $bkDir = Join-Path $homePath 'backups'
    $backups = @(Get-ChildItem -LiteralPath $bkDir -Directory -Filter 'data-*' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    foreach ($bk in $backups) {
        $it = New-Object System.Windows.Controls.ComboBoxItem
        $it.Content = $bk.Name
        $it.Tag = $bk.FullName
        [void]$ui.CmbBackup.Items.Add($it)
    }
    if ($ui.CmbBackup.Items.Count -gt 0) { $ui.CmbBackup.SelectedIndex = 0 }
}

function Restore-SavesBackup {
    $b = Get-Build
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        Show-Notification (T 'app.title') (T 'msg.closeGameFirst') 'warning' 8
        return
    }
    $homePath = Get-HomePath $b
    if (-not $homePath) { return }
    $bkDir = Join-Path $homePath 'backups'
    $backups = @(Get-ChildItem -LiteralPath $bkDir -Directory -Filter 'data-*' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    if ($backups.Count -eq 0) {
        Show-Notification (T 'app.title') ((T 'msg.noBackup') -f $b.name) 'warning' 8
        return
    }
    $latest = $backups[0]
    $selected = $ui.CmbBackup.SelectedItem
    if ($selected -and $selected.Tag -and (Test-Path -LiteralPath ([string]$selected.Tag))) {
        $latest = Get-Item -LiteralPath ([string]$selected.Tag)
    }
    $ans = Show-Confirm (T 'app.title') (((T 'confirm.restoreBackup') -f $b.name) + "`n`n" + $latest.Name)
    if ($ans -ne 'Yes') { return }
    Backup-Saves $b
    $srcProfiles = @(Get-ProfileDirs $latest.FullName)
    if ($srcProfiles.Count -eq 0) {
        Show-Notification (T 'app.title') ((T 'msg.noBackup') -f $b.name) 'warning' 8
        return
    }
    $src = $srcProfiles | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $data = Get-SavesDataDir $b
    if (-not (Test-Path -LiteralPath $data)) { New-Item -ItemType Directory -Force -Path $data | Out-Null }
    $dstProfiles = @(Get-ProfileDirs $data)
    $match = $dstProfiles | Where-Object { $_.Name -ieq $src.Name } | Select-Object -First 1
    if ($match) { $dstProf = $match.FullName }
    elseif ($dstProfiles.Count -gt 0) { $dstProf = ($dstProfiles | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName }
    else { $dstProf = Join-Path $data $src.Name; New-Item -ItemType Directory -Force -Path $dstProf | Out-Null }
    foreach ($sub in @('saves', 'storage')) {
        $s = Join-Path $src.FullName $sub
        $d = Join-Path $dstProf $sub
        if (Test-Path -LiteralPath $s) {
            if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue }
            Copy-Item -LiteralPath $s -Destination $d -Recurse -Force
        }
    }
    Add-LogT 'msg.restoreDone' @($b.name)
    Show-Notification (T 'app.title') ((T 'msg.restoreDone') -f $b.name) 'success' 8
    Update-Status
    try { Refresh-SaveSummary } catch { }
    try { Refresh-BackupList } catch { }
}

function Import-Saves {
    $b = Get-Build
    if ($b.process -and (Get-Process -Name $b.process -ErrorAction SilentlyContinue)) {
        Show-Notification (T 'app.title') ((T 'msg.savesCloseGame')) 'warning' 8
        return
    }
    $ans = Show-Confirm (T 'app.title') (T 'msg.savesChoose') (T 'common.yes') (T 'common.no') (T 'common.cancel')
    if ($ans -eq '' -or $ans -eq 'Cancel') { return }
    Add-Type -AssemblyName System.Windows.Forms
    $useZip = ($ans -eq 'Yes')
    $source = ''
    if ($useZip) {
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = T 'msg.savesPickZip'
        $dlg.Filter = (T 'dialog.zip') + '|*.zip|' + (T 'dialog.allFiles') + '|*.*'
        if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $source = $dlg.FileName
    } else {
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = T 'msg.savesPickFolder'
        if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $source = $dlg.SelectedPath
    }
    $temp = ''
    try {
        if ($useZip) {
            $temp = Join-Path $env:TEMP ('spectre-saves-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Force -Path $temp | Out-Null
            Expand-Archive -LiteralPath $source -DestinationPath $temp -Force
            $source = $temp
        }
        $found = Find-SavesSource $source
        if (-not $found) {
            Show-Notification (T 'app.title') ((T 'msg.savesNotFound')) 'warning' 8
            return
        }
        $target = Resolve-TargetProfile $b ([string]$found.Profile) ([string]$found.ProfileId)
        if (-not $target) {
            Show-Notification (T 'app.title') ((T 'msg.savesNoProfile')) 'warning' 8
            return
        }
        Backup-SavesFolder $b $target
        $targetSaves = Join-Path $target 'saves'
        New-Item -ItemType Directory -Force -Path $targetSaves | Out-Null
        Get-ChildItem -LiteralPath $found.Saves -Force -ErrorAction SilentlyContinue | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination $targetSaves -Recurse -Force -ErrorAction SilentlyContinue
        }
        $n = @(Get-ChildItem -LiteralPath $found.Saves -Recurse -File -Force -ErrorAction SilentlyContinue).Count
        $storageCopied = $false
        if ($found.Storage -and (Test-Path -LiteralPath $found.Storage)) {
            $targetStorage = Join-Path $target 'storage'
            New-Item -ItemType Directory -Force -Path $targetStorage | Out-Null
            Get-ChildItem -LiteralPath $found.Storage -Force -ErrorAction SilentlyContinue | ForEach-Object {
                Copy-Item -LiteralPath $_.FullName -Destination $targetStorage -Recurse -Force -ErrorAction SilentlyContinue
            }
            $storageCopied = $true
        }
        $slots = @(Get-ChildItem -LiteralPath $targetSaves -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
        $slotText = if ($slots.Count -gt 0) { (($slots | Select-Object -First 8) -join ', ') } else { '-' }
        $buildName = [string]$b.name
        $profName = Split-Path -Leaf $target
        $stText = if ($storageCopied) { T 'saves.storageOk' } else { T 'saves.storageMissing' }
        Add-LogT 'log.savesImported' @($buildName, $profName, $n, $stText, $slotText, $targetSaves)
        $ui.TxtSavesStatus.Text = (T 'msg.savesImported')
        Update-Status
        $msg = (T 'msg.savesImported') + "`n`n" + (T 'saves.summaryBuild') + ": $buildName`n" + (T 'saves.summaryProfile') + ": $profName`n" + (T 'saves.summaryFiles') + ": $n`n$stText`n" + (T 'saves.summarySlot') + ": $slotText`n`n$targetSaves"
        if (-not $storageCopied) { $msg += "`n`n" + (T 'msg.savesStorageMissing') }
        if ($storageCopied) { Show-Notification (T 'app.title') ($msg) 'info' 8 }
        else { Show-Notification (T 'app.title') ($msg) 'warning' 12 }
        if ($n -eq 0) { Show-Notification (T 'app.title') ((T 'msg.savesNotFound')) 'warning' 8 }
    } catch {
        Add-LogT 'log.savesImportFail' @($_.Exception.Message)
        Show-Notification (T 'app.title') (((T 'msg.savesImportFail') + $_.Exception.Message)) 'error' 10
    } finally {
        if ($temp) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
    }
    try { Refresh-SaveSummary } catch { }
}

function Export-Saves {
    $b = Get-Build
    $data = Get-SavesDataDir $b
    $profiles = Get-ProfileDirs $data
    if ($profiles.Count -eq 0) {
        Show-Notification (T 'app.title') ((T 'msg.savesNone')) 'info' 5
        return
    }
    $profile = $profiles | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $saves = Join-Path $profile.FullName 'saves'
    if (-not (Test-Path -LiteralPath $saves)) {
        Show-Notification (T 'app.title') ((T 'msg.savesNone')) 'info' 5
        return
    }
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Title = T 'msg.savesExportTitle'
    $dlg.Filter = (T 'dialog.zip') + '|*.zip'
    $safe = ($b.name -replace '[^A-Za-z0-9._-]', '-')
    $dlg.FileName = "$safe-saves-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.zip'
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    $stage = Join-Path $env:TEMP ('spectre-saves-' + [guid]::NewGuid().ToString('N'))
    try {
        New-Item -ItemType Directory -Force -Path $stage | Out-Null
        Copy-Item -LiteralPath $saves -Destination (Join-Path $stage 'saves') -Recurse -Force
        $storage = Join-Path $profile.FullName 'storage'
        if (Test-Path -LiteralPath $storage) { Copy-Item -LiteralPath $storage -Destination (Join-Path $stage 'storage') -Recurse -Force }
        if (Test-Path -LiteralPath $dlg.FileName) { Remove-Item -LiteralPath $dlg.FileName -Force -ErrorAction SilentlyContinue }
        Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $dlg.FileName -Force
        Add-LogT 'log.savesExportDone' @($dlg.FileName)
        $ui.TxtSavesStatus.Text = (T 'msg.savesExportDone') + (Split-Path -Leaf $dlg.FileName)
        Show-Notification (T 'app.title') (((T 'msg.savesExportDone') + "`n`n$($dlg.FileName)")) 'info' 5
        try { Start-Process explorer.exe "/select,`"$($dlg.FileName)`"" } catch { }
    } catch {
        Add-LogT 'log.savesExportFail' @($_.Exception.Message)
        Show-Notification (T 'app.title') (((T 'msg.savesExportFail') + $_.Exception.Message)) 'error' 10
    } finally {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
    try { Refresh-SaveSummary } catch { }
}

function Open-SavesFolder {
    $b = Get-Build
    $data = Get-SavesDataDir $b
    if ($data -and (Test-Path -LiteralPath $data)) {
        Start-Process explorer.exe $data
    } else {
        Show-Notification (T 'app.title') ((T 'msg.savesNone')) 'info' 5
    }
}

function Get-AssetSha($asset) {
    if ($asset -and $asset.digest) { return ([string]$asset.digest -replace '^sha256:', '') }
    return ''
}

function Test-ReleaseAssetName([string]$name, $b) {
    if (-not $b) { return $true }
    $filter = [string]$b.assetFilter
    if ($filter -eq 'windows-nvidia') {
        return ($name -match 'windows') -and ($name -notmatch 'amd|arc|linux|proton')
    }
    if (-not $filter) { return $true }
    return ($name -match [regex]::Escape($filter))
}

function Select-VodkaReleaseAsset($b, $assets) {
    $zips = @($assets | Where-Object { $_ -and ([string]$_.name -match '(?i)\.zip$') })
    if ($zips.Count -eq 0) { return $null }
    $filtered = @($zips | Where-Object { Test-ReleaseAssetName ([string]$_.name) $b })
    if ($filtered.Count -eq 0) { $filtered = @($zips | Where-Object { [string]$_.name -match '(?i)vodka.*\.zip$' }) }
    if ($filtered.Count -eq 0) { return $null }
    $repoName = ''
    try { $repoName = ([string]$b.updateRepo -split '/')[-1] } catch { }
    if ($repoName) {
        $repoMatch = @($filtered | Where-Object { [string]$_.name -match ('(?i)(^|[-_.])' + [regex]::Escape($repoName) + '([-_.]|$)') })
        if ($repoMatch.Count -gt 0) { $filtered = $repoMatch }
    }
    $standard = @($filtered | Where-Object { [string]$_.name -notmatch '(?i)(^|[-_.])nr([-_.]|$)|neural' })
    if ($standard.Count -gt 0) { $filtered = $standard }
    return ($filtered | Sort-Object @{Expression={ ([string]$_.name).Length }} | Select-Object -First 1)
}

# --- Radicle forge support (rad:z...) ---
# Radicle identifiers look like "rad:z<base58>" and may carry a seed node ("rad:z...@host")
# or arrive as an explorer URL (https://radicle.network/nodes/<seed>/rad%3A...).
function ConvertFrom-RadicleRepo([string]$value) {
    if (-not $value) { return $null }
    $raw = $value.Trim()
    if ($raw -notmatch '(?i)rad(?:%3A|:)') { return $null }
    $decoded = $raw
    try { $decoded = [Uri]::UnescapeDataString($raw) } catch { }
    $rid = ''
    $seed = ''
    if ($decoded -match '(?i)(rad:z[1-9A-HJ-NP-Za-km-z]+)@([^/\s?#]+)') {
        $rid = $Matches[1]; $seed = $Matches[2]
    } elseif ($decoded -match '(?i)radicle\.network/nodes/([^/\s?#]+)/(rad:z[1-9A-HJ-NP-Za-km-z]+)') {
        $seed = $Matches[1]; $rid = $Matches[2]
    } elseif ($decoded -match '(?i)https?://([^/\s?#]+)/.*?(rad:z[1-9A-HJ-NP-Za-km-z]+)') {
        $seed = $Matches[1]; $rid = $Matches[2]
    } elseif ($decoded -match '(?i)(rad:z[1-9A-HJ-NP-Za-km-z]+)') {
        $rid = $Matches[1]
    } else { return $null }
    $seed = ([string]$seed -replace '^https?://', '' -replace '/.*$', '')
    $webSeed = if ($seed -and $seed -notmatch '(?i)^radicle\.network$') { $seed } else { 'oak.radicle.garden' }
    return [pscustomobject]@{
        Rid = $rid
        Seed = $seed
        Raw = $raw
        WebUrl = "https://radicle.network/nodes/$webSeed/$([Uri]::EscapeDataString($rid))"
    }
}

function Get-BuildRadicleInfo($b) {
    if (-not $b) { return $null }
    foreach ($k in @('radicleRepo', 'radicle', 'portwatchRepo', 'repoUrl', 'sourceRepo', 'updateRepo')) {
        $p = $b.PSObject.Properties[$k]
        if (-not $p -or -not $p.Value) { continue }
        $r = ConvertFrom-RadicleRepo ([string]$p.Value)
        if ($r) { return $r }
    }
    return $null
}

function Get-RadicleApiBases($info) {
    $bases = New-Object System.Collections.Generic.List[string]
    if ($info -and $info.Seed) {
        $h = ([string]$info.Seed -replace '^https?://', '' -replace '/.*$', '')
        if ($h -and $h -notmatch '(?i)^radicle\.network$') { $bases.Add("https://$h") }
    }
    foreach ($h in @('https://oak.radicle.garden', 'https://iris.radicle.network', 'https://seed.radicle.dev')) {
        if (-not $bases.Contains($h)) { $bases.Add($h) }
    }
    return $bases.ToArray()
}

function Invoke-RadicleApi {
    param($info, [string]$path = '', [int]$timeoutSec = 10, [switch]$AllowMissing)
    if (-not $info -or -not $info.Rid) { return $null }
    $key = ([string]$info.Rid).ToLowerInvariant()
    $bases = @(Get-RadicleApiBases $info)
    if ($script:radicleApiBase -and $script:radicleApiBase[$key]) {
        $pref = [string]$script:radicleApiBase[$key]
        $bases = @($pref) + @($bases | Where-Object { $_ -ne $pref })
    }
    $headers = @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/json' }
    $relPath = if ($path) { '/' + $path.TrimStart('/') } else { '' }
    $lastErr = $null
    foreach ($base in $bases) {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $res = Invoke-RestMethod -Uri "$base/api/v1/repos/$($info.Rid)$relPath" -Headers $headers -TimeoutSec $timeoutSec
            if (-not $script:radicleApiBase) { $script:radicleApiBase = @{} }
            $script:radicleApiBase[$key] = $base
            return $res
        } catch { $lastErr = $_.Exception }
    }
    if ($AllowMissing) { return $null }
    if ($lastErr) { throw $lastErr }
    return $null
}

function Get-RadicleGitBase($info) {
    if (-not $info -or -not $info.Rid) { return '' }
    $key = ([string]$info.Rid).ToLowerInvariant()
    if ($script:radicleApiBase -and $script:radicleApiBase[$key]) { return [string]$script:radicleApiBase[$key] }
    $bases = @(Get-RadicleApiBases $info)
    if ($bases.Count -gt 0) { return [string]$bases[0] }
    return ''
}

function Get-RadicleGitUrl($info) {
    $base = Get-RadicleGitBase $info
    if (-not $base -or -not $info -or -not $info.Rid) { return '' }
    return "$base/$($info.Rid)"
}

function Get-RadicleRepoInfo($info) {
    if (-not $info -or -not $info.Rid) { return $null }
    $key = ([string]$info.Rid).ToLowerInvariant()
    if ($script:radicleRepoCache -and $script:radicleRepoCache[$key] -and ((Get-Date) - $script:radicleRepoCache[$key].At).TotalMinutes -lt 5) {
        return $script:radicleRepoCache[$key].Info
    }
    $doc = Invoke-RadicleApi $info '' 10
    if (-not $doc) { return $null }
    $head = ''; $branch = ''; $name = ''; $desc = ''
    try {
        $proj = $doc.payloads.'xyz.radicle.project'
        if ($proj) {
            if ($proj.meta -and $proj.meta.head) { $head = [string]$proj.meta.head }
            if ($proj.data) {
                $name = [string]$proj.data.name
                $desc = [string]$proj.data.description
                if ($proj.data.defaultBranch) { $branch = ([string]$proj.data.defaultBranch -replace '^refs/heads/', '') }
            }
        }
    } catch { }
    if (-not $branch) { $branch = ([string]$doc.defaultBranch -replace '^refs/heads/', '') }
    if (-not $branch) { $branch = 'main' }
    if (-not $head) { try { $head = [string]$doc.refs.refs."refs/heads/$branch" } catch { } }
    $obj = [pscustomobject]@{ Rid = [string]$info.Rid; Name = $name; Description = $desc; Head = $head; Branch = $branch; Raw = $doc }
    if (-not $script:radicleRepoCache) { $script:radicleRepoCache = @{} }
    $script:radicleRepoCache[$key] = @{ At = Get-Date; Info = $obj }
    return $obj
}

function Get-RadicleRefs($info, [switch]$Force) {
    if (-not $info -or -not $info.Rid) { return $null }
    $key = ([string]$info.Rid).ToLowerInvariant()
    if (-not $Force -and $script:radicleRefsCache -and $script:radicleRefsCache[$key] -and ((Get-Date) - $script:radicleRefsCache[$key].At).TotalMinutes -lt 5) {
        return $script:radicleRefsCache[$key].Refs
    }
    $tags = @{}
    $heads = @{}
    $headSha = ''
    $gitUrl = Get-RadicleGitUrl $info
    if ($git -and $gitUrl) {
        try {
            $out = @(& $git ls-remote $gitUrl 2>$null)
            foreach ($line in $out) {
                if ([string]$line -match '^([0-9a-fA-F]{40})\s+(.+)$') {
                    $sha = $Matches[1]; $ref = $Matches[2].Trim()
                    if ($ref -eq 'HEAD') { $headSha = $sha }
                    elseif ($ref -match '^refs/namespaces/[^/]+/refs/heads/(.+)$') { $heads[$Matches[1]] = $sha }
                    elseif ($ref -match '^refs/heads/(.+)$') { $heads[$Matches[1]] = $sha }
                    elseif ($ref -match '^refs/namespaces/[^/]+/refs/tags/(.+)$') { $tags[$Matches[1]] = $sha }
                    elseif ($ref -match '^refs/tags/(.+)$') { $tags[$Matches[1]] = $sha }
                }
            }
        } catch { }
    }
    if (-not $headSha -or $tags.Count -eq 0) {
        # HTTP API fallback (also covers machines without git).
        try {
            $doc = Invoke-RadicleApi $info '' 10 -AllowMissing
            if ($doc) {
                if ($doc.refs -and $doc.refs.refs) {
                    foreach ($rp in @($doc.refs.refs.PSObject.Properties)) {
                        $ref = [string]$rp.Name
                        $val = [string]$rp.Value
                        if ($ref -notmatch '^[0-9a-fA-F]{40}$') { continue }
                        if ($ref -match '^refs/heads/(.+)$') { if (-not $heads.ContainsKey($Matches[1])) { $heads[$Matches[1]] = $val } }
                        elseif ($ref -match '^refs/tags/(.+)$') { if (-not $tags.ContainsKey($Matches[1])) { $tags[$Matches[1]] = $val } }
                    }
                }
                if ($doc.refs -and $doc.refs.tags) {
                    try {
                        foreach ($tp in @($doc.refs.tags.PSObject.Properties)) {
                            $tv = $tp.Value
                            if ($tv -is [string]) { if (-not $tags.ContainsKey($tp.Name)) { $tags[$tp.Name] = $tv } }
                            elseif ($tv -and $tv.PSObject.Properties['target']) { if (-not $tags.ContainsKey($tp.Name)) { $tags[$tp.Name] = [string]$tv.target } }
                        }
                    } catch { }
                }
                if (-not $headSha) {
                    try { $headSha = [string]$doc.payloads.'xyz.radicle.project'.meta.head } catch { }
                }
            }
        } catch { }
    }
    $obj = [pscustomobject]@{ Head = $headSha; Heads = $heads; Tags = $tags }
    if (-not $script:radicleRefsCache) { $script:radicleRefsCache = @{} }
    $script:radicleRefsCache[$key] = @{ At = Get-Date; Refs = $obj }
    return $obj
}

function Get-RadicleRawFile($info, [string]$sha, [string]$path) {
    if (-not $info -or -not $info.Rid -or -not $path) { return '' }
    if (-not $sha -or $sha -eq 'HEAD') {
        $ri = Get-RadicleRepoInfo $info
        if ($ri) { $sha = $ri.Head }
    }
    if (-not $sha) { return '' }
    $key = ([string]$info.Rid).ToLowerInvariant()
    $bases = @(Get-RadicleApiBases $info)
    if ($script:radicleApiBase -and $script:radicleApiBase[$key]) {
        $pref = [string]$script:radicleApiBase[$key]
        $bases = @($pref) + @($bases | Where-Object { $_ -ne $pref })
    }
    foreach ($base in $bases) {
        try {
            $r = Invoke-WebRequest -Uri "$base/raw/$($info.Rid)/$sha/$($path.TrimStart('/'))" -UseBasicParsing -TimeoutSec 15
            if ($r.Content -is [byte[]]) { return [Text.Encoding]::UTF8.GetString($r.Content) }
            return [string]$r.Content
        } catch { }
    }
    return ''
}

function Get-RadicleChangelogDates($info) {
    if (-not $info -or -not $info.Rid) { return @{} }
    $key = ([string]$info.Rid).ToLowerInvariant()
    if ($script:radicleChangelogCache -and $script:radicleChangelogCache[$key] -and ((Get-Date) - $script:radicleChangelogCache[$key].At).TotalMinutes -lt 10) {
        return $script:radicleChangelogCache[$key].Dates
    }
    $dates = @{}
    try {
        $txt = Get-RadicleRawFile $info '' 'CHANGELOG.md'
        if ($txt) {
            foreach ($line in ($txt -split "`r?`n")) {
                if ($line -match '^##\s+\[?v?(\d+\.\d+(?:\.\d+)?(?:[-.][0-9A-Za-z.]+)?)\]?(?:\s*[-–]\s*(\d{4}-\d{2}-\d{2}))?') {
                    if ($Matches[2] -and -not $dates.ContainsKey($Matches[1])) { $dates[$Matches[1]] = $Matches[2] }
                }
            }
        }
    } catch { }
    if (-not $script:radicleChangelogCache) { $script:radicleChangelogCache = @{} }
    $script:radicleChangelogCache[$key] = @{ At = Get-Date; Dates = $dates }
    return $dates
}

function Get-RadicleVersionTags($info) {
    if (-not $info -or -not $info.Rid) { return @() }
    $refs = Get-RadicleRefs $info
    $dates = @{}
    try { $dates = Get-RadicleChangelogDates $info } catch { }
    $items = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    if ($refs -and $refs.Tags) {
        foreach ($tag in @($refs.Tags.Keys)) {
            $t = [string]$tag
            $ver = ($t -replace '^[vV]', '')
            if ($ver -notmatch '^\d+(?:\.\d+)+') { continue }
            if ($seen.ContainsKey($ver.ToLowerInvariant())) { continue }
            $seen[$ver.ToLowerInvariant()] = $true
            $dt = [datetime]'1970-01-01'
            if ($dates.ContainsKey($ver)) {
                try { $dt = [datetime]::ParseExact([string]$dates[$ver], 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) } catch { }
            }
            [void]$items.Add([pscustomobject]@{
                Tag = $t
                Version = $ver
                Pre = [bool]($ver -match '(?i)(alpha|beta|rc|pre|dev)')
                Date = $dt
                Sha = [string]$refs.Tags[$tag]
            })
        }
    }
    if ($items.Count -eq 0 -and $dates.Count -gt 0) {
        # No git tags available: fall back to version headings in CHANGELOG.md (source version detection).
        foreach ($ver in @($dates.Keys)) {
            $dt = [datetime]'1970-01-01'
            try { $dt = [datetime]::ParseExact([string]$dates[$ver], 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) } catch { }
            [void]$items.Add([pscustomobject]@{
                Tag = "v$ver"
                Version = $ver
                Pre = [bool]($ver -match '(?i)(alpha|beta|rc|pre|dev)')
                Date = $dt
                Sha = $(if ($refs) { [string]$refs.Head } else { '' })
            })
        }
    }
    $sorted = @($items | Sort-Object -Property @{Expression = { $m = [regex]::Match([string]$_.Version, '^\d+(?:\.\d+){0,2}'); if ($m.Success) { try { [version]$m.Value } catch { [version]'0.0' } } else { [version]'0.0' } }}, @{Expression = { $_.Date }} -Descending)
    return $sorted
}

function Get-RadicleCommits($info, [string]$ref = '', [int]$max = 50) {
    if (-not $info -or -not $info.Rid) { return @() }
    $refSha = ''
    if ($ref -and $ref -match '^[0-9a-fA-F]{40}$') { $refSha = $ref }
    elseif ($ref) {
        try {
            $refs = Get-RadicleRefs $info
            if ($refs -and $refs.Tags -and $refs.Tags.ContainsKey($ref)) { $refSha = [string]$refs.Tags[$ref] }
            elseif ($refs -and $refs.Heads -and $refs.Heads.ContainsKey($ref)) { $refSha = [string]$refs.Heads[$ref] }
            elseif ($refs -and $ref -eq 'HEAD' -and $refs.Head) { $refSha = [string]$refs.Head }
        } catch { }
    }
    if ($refSha) { $doc = Invoke-RadicleApi $info ("commits/$refSha") 12 }
    else { $doc = Invoke-RadicleApi $info ("commits?per_page=$max") 12 }
    # /commits/<sha> returns a single { commit, diff } object instead of a plain list.
    if ($doc -and $doc.PSObject.Properties['commit'] -and $doc.commit -and $doc.commit.PSObject.Properties['id']) { $doc = @($doc.commit) }
    $out = @()
    foreach ($c in @($doc)) {
        if (-not $c -or -not $c.id) { continue }
        $cid = [string]$c.id
        $summary = [string]$c.summary
        $desc = [string]$c.description
        $msg = if ($desc) { "$summary`n`n$desc" } elseif ($summary) { $summary } else { [string]$c.message }
        $when = (Get-Date).ToString('o')
        try {
            if ($c.committer -and $c.committer.time) { $when = [DateTimeOffset]::FromUnixTimeSeconds([long]$c.committer.time).LocalDateTime.ToString('o') }
            elseif ($c.commit -and $c.commit.author -and $c.commit.author.date) { $when = [string]$c.commit.author.date }
        } catch { }
        $out += [pscustomobject]@{
            sha = $cid
            commit = [pscustomobject]@{
                message = $msg
                author = [pscustomobject]@{ date = $when; name = $(if ($c.author -and $c.author.name) { [string]$c.author.name } else { '' }) }
            }
        }
    }
    return $out
}

function Get-RadicleReleases($b) {
    if (-not $b) { return @() }
    $info = Get-BuildRadicleInfo $b
    if (-not $info) { return @() }
    $out = @()
    # Native Radicle releases (COBs), when the project publishes them.
    try {
        $doc = Invoke-RadicleApi $info 'releases' 10 -AllowMissing
        foreach ($r in @($doc)) {
            if (-not $r) { continue }
            $tag = ''
            foreach ($k in @('tag', 'version', 'name', 'title')) {
                if ($r.PSObject.Properties[$k] -and $r.$k) { $tag = [string]$r.$k; break }
            }
            if (-not $tag) { continue }
            $ver = ($tag -replace '^[vV]', '')
            $assets = @()
            foreach ($ak in @('assets', 'artifacts', 'files')) {
                $ap = $r.PSObject.Properties[$ak]
                if (-not $ap -or -not $ap.Value) { continue }
                foreach ($a in @($ap.Value)) {
                    if (-not $a) { continue }
                    $an = ''; $au = ''
                    foreach ($nk in @('name', 'file', 'filename', 'path')) { if ($a.PSObject.Properties[$nk] -and $a.$nk) { $an = [IO.Path]::GetFileName([string]$a.$nk); break } }
                    foreach ($uk in @('browser_download_url', 'download_url', 'url', 'href')) { if ($a.PSObject.Properties[$uk] -and $a.$uk -and ([string]$a.$uk -match '^https?://')) { $au = [string]$a.$uk; break } }
                    if ($an -and $au) { $assets += [pscustomobject]@{ name = $an; browser_download_url = $au; size = 0; digest = '' } }
                }
            }
            $dt = Get-Date
            foreach ($dk in @('published_at', 'timestamp', 'created_at', 'date')) {
                if ($r.PSObject.Properties[$dk] -and $r.$dk) { try { $dt = [datetime]$r.$dk; break } catch { } }
            }
            $title = $tag
            if ($r.PSObject.Properties['title'] -and $r.title) { $title = [string]$r.title }
            elseif ($r.PSObject.Properties['name'] -and $r.name) { $title = [string]$r.name }
            $out += [pscustomobject]@{
                tag_name = $tag
                name = $title
                prerelease = [bool]($ver -match '(?i)(alpha|beta|rc|pre|dev)')
                draft = $false
                published_at = $dt.ToString('o')
                html_url = $info.WebUrl
                assets = @($assets)
                radicle_release = $true
            }
        }
    } catch { }
    # Tags in the Radicle repository are a reliable version signal even without release assets.
    if ($out.Count -eq 0) {
        foreach ($t in @(Get-RadicleVersionTags $info)) {
            $tag = [string]$t.Tag
            if (-not $tag) { continue }
            $out += [pscustomobject]@{
                tag_name = $tag
                name = "$($b.name) $($t.Version)"
                prerelease = [bool]$t.Pre
                draft = $false
                published_at = ([datetime]$t.Date).ToString('o')
                html_url = $info.WebUrl
                assets = @()
                radicle_source = $true
                radicle_sha = [string]$t.Sha
            }
        }
    }
    return $out
}

# Parse "owner/repo", "host/owner/repo" or "https://host/owner/repo(.git)" into forge coordinates.
function ConvertTo-ForgeRepoInfo([string]$value, [string]$defaultHost = 'github.com') {
    if (-not $value) { return $null }
    $raw = $value.Trim()
    if (-not $raw) { return $null }
    if (ConvertFrom-RadicleRepo $raw) { return $null }
    $hostName = if ($defaultHost) { $defaultHost.Trim() } else { 'github.com' }
    $path = $raw
    if ($raw -match '^https?://([^/]+)/(.+)$') {
        $hostName = $Matches[1]
        $path = $Matches[2]
    }
    $path = ($path -replace '[?#].*$', '').Trim('/')
    $owner = ''; $repoName = ''
    if ($path -match '^((?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,})(?::\d+)?/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)$') {
        $hostName = $Matches[1]
        $owner = $Matches[2]
        $repoName = ($Matches[3] -replace '\.git$', '')
    } elseif ($path -match '^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)$') {
        $owner = $Matches[1]
        $repoName = ($Matches[2] -replace '\.git$', '')
    } else {
        return $null
    }
    if (-not $hostName -or -not $owner -or -not $repoName) { return $null }
    $hostName = $hostName.ToLowerInvariant()
    return [pscustomobject]@{
        Host = $hostName
        Owner = $owner
        Repo = $repoName
        FullName = "$owner/$repoName"
        IsGitHub = ($hostName -match '(?i)(^|\.)github\.com$')
        IsCodefloe = ($hostName -match '(?i)(^|\.)codefloe\.com$')
        IsGtaHub = ($hostName -match '(?i)(^|\.)git\.gtahub\.st$')
        WebUrl = "https://$hostName/$owner/$repoName"
    }
}

function Get-BuildForgeInfo($b) {
    if (-not $b) { return $null }
    $hostName = [string]$b.releaseHost
    if (-not $hostName) { $hostName = [string]$b.repoHost }
    if (-not $hostName -and [string]$b.repoUrl -match '^https?://([^/]+)/') { $hostName = $Matches[1] }
    $candidates = @([string]$b.updateRepo, [string]$b.portwatchRepo, [string]$b.repoUrl, [string]$b.sourceRepo)
    foreach ($c in $candidates) {
        if (-not $c) { continue }
        $info = ConvertTo-ForgeRepoInfo $c $hostName
        if ($info) { return $info }
    }
    return $null
}

function Get-ApiBase($b) {
    $info = Get-BuildForgeInfo $b
    if ($info -and -not $info.IsGitHub) { return "https://$($info.Host)/api/v1" }
    return 'https://api.github.com'
}
function Get-ReleaseApiBase($b) {
    $hostName = [string]$b.releaseHost
    if (-not $hostName) {
        $info = Get-BuildForgeInfo $b
        if ($info) { $hostName = $info.Host }
    }
    if ($hostName) {
        if ($hostName -match '(?i)github\.com') { return 'https://api.github.com' }
        return "https://$hostName/api/v1"
    }
    return (Get-ApiBase $b)
}
function Get-ReleaseApiCandidates($b) {
    $cands = @()
    $base = Get-ReleaseApiBase $b
    $info = Get-BuildForgeInfo $b
    $repo = if ($info) { $info.FullName } else { [string]$b.updateRepo }
    $primaryHost = ''
    try { $primaryHost = ([uri]$base).Host.ToLowerInvariant() } catch { }
    if ($base -and $repo) { $cands += [pscustomobject]@{ Base = $base; Repo = $repo } }
    # VODKA moved to git.vodka.build; when it is blocked/unreachable, try the official GTA Hub mirror and its read-only copy.
    if ($repo -eq 'skuza/vodka' -and $primaryHost -notmatch '(?i)github\.com$') {
        foreach ($fb in @(
            [pscustomobject]@{ Base = 'https://git.gtahub.st/api/v1'; Repo = 'skuza/vodka' },
            [pscustomobject]@{ Base = 'https://git.gtahub.st/api/v1'; Repo = 'github/git.vodka.build--skuza--vodka' }
        )) {
            $dup = $false
            foreach ($c in $cands) { if ($c.Base -eq $fb.Base -and $c.Repo -eq $fb.Repo) { $dup = $true; break } }
            if (-not $dup) { $cands += $fb }
        }
    }
    # Victory Bogdy lives on git.victorybogdy.com; GTA Hub mirrors the official repository (releases included), so the
    # launcher can still list and download versions when the project host is unreachable.
    if ($repo -eq 'victory-bogdy/victory-bogdy' -and $primaryHost -notmatch '(?i)github\.com$') {
        foreach ($fb in @(
            [pscustomobject]@{ Base = 'https://git.gtahub.st/api/v1'; Repo = 'github/git.victorybogdy.com--victory-bogdy--victory-bogdy' },
            [pscustomobject]@{ Base = 'https://git.gtahub.st/api/v1'; Repo = 'github/ByBogdy--victory-bogdy' }
        )) {
            $dup = $false
            foreach ($c in $cands) { if ($c.Base -eq $fb.Base -and $c.Repo -eq $fb.Repo) { $dup = $true; break } }
            if (-not $dup) { $cands += $fb }
        }
    }
    # Codefloe is Gitea-based, but its release downloads are rate-limited and newer releases leave assets empty, linking
    # to GTA Hub in the release body. The project is mirrored one-to-one on GTA Hub (git.gtahub.st/<owner>/<repo>).
    if ($primaryHost -match '(?i)(^|\.)codefloe\.com$' -and $repo) {
        $fb = [pscustomobject]@{ Base = 'https://git.gtahub.st/api/v1'; Repo = $repo }
        $dup = $false
        foreach ($c in $cands) { if ($c.Base -eq $fb.Base -and $c.Repo -eq $fb.Repo) { $dup = $true; break } }
        if (-not $dup) { $cands += $fb }
    }
    # Generic GTA Hub mirror naming for other non-GitHub forges: github/<host>--<owner>--<repo>.
    if ($primaryHost -and $primaryHost -notmatch '(?i)(^|\.)github\.com$|(^|\.)codefloe\.com$' -and $repo -match '^([^/]+)/([^/]+)$') {
        $fb = [pscustomobject]@{ Base = 'https://git.gtahub.st/api/v1'; Repo = "github/$primaryHost--$($Matches[1])--$($Matches[2])" }
        $dup = $false
        foreach ($c in $cands) { if ($c.Base -eq $fb.Base -and $c.Repo -eq $fb.Repo) { $dup = $true; break } }
        if (-not $dup) { $cands += $fb }
    }
    return $cands
}
function Get-ReleaseCandidateUrls($b, [string]$kind = 'list', [string]$tag = '', [int]$limit = 50) {
    $urls = @()
    $escTag = [uri]::EscapeDataString([string]$tag)
    foreach ($c in @(Get-ReleaseApiCandidates $b)) {
        if ($kind -eq 'tag') {
            $urls += "$($c.Base)/repos/$($c.Repo)/releases/tags/$escTag"
        } elseif ($c.Base -like '*github.com*') {
            $urls += "$($c.Base)/repos/$($c.Repo)/releases?per_page=$limit"
        } else {
            $urls += "$($c.Base)/repos/$($c.Repo)/releases?limit=$limit"
        }
    }
    return $urls
}

# Codefloe release lists can have empty assets while the body points to GTA Hub downloads. Merge mirror assets first so
# downloads avoid Codefloe's HTTP 429 limit, then fall back to links found in the release body.
function Get-CodefloeGtaHubReleases([string]$repoFullName, [int]$limit = 50) {
    $headers = @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/json' }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $resp = Invoke-RestMethod -Uri "https://git.gtahub.st/api/v1/repos/$repoFullName/releases?limit=$limit" -Headers $headers -TimeoutSec 12
        return @($resp | ForEach-Object { $_ })
    } catch { return @() }
}
function Merge-CodefloeReleaseAssets($rel, $mirrorRel) {
    if (-not $rel) { return }
    $merged = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    $addAsset = {
        param($asset)
        if (-not $asset) { return }
        $nm = [string]$asset.name
        if (-not $nm) { return }
        $k = $nm.ToLowerInvariant()
        if ($seen.ContainsKey($k)) { return }
        $seen[$k] = $true
        [void]$merged.Add($asset)
    }
    if ($mirrorRel -and $mirrorRel.PSObject.Properties['assets']) {
        foreach ($a in @($mirrorRel.assets)) { & $addAsset $a }
    }
    if ($rel.PSObject.Properties['assets']) {
        foreach ($a in @($rel.assets)) { & $addAsset $a }
    }
    $body = [string]$rel.body
    $sawGtaHubDownload = $false
    if ($body) {
        foreach ($m in [regex]::Matches($body, 'https?://git\.gtahub\.st/[^\s\)\]"''<>]+/releases/download/[^\s\)\]"''<>]+')) {
            $u = $m.Value.TrimEnd('.', ',', ';', '*')
            if (-not $u) { continue }
            $sawGtaHubDownload = $true
            $nm = [IO.Path]::GetFileName(($u -split '\?')[0])
            if (-not $nm) { continue }
            $k = $nm.ToLowerInvariant()
            if (-not $seen.ContainsKey($k)) {
                $seen[$k] = $true
                [void]$merged.Add([pscustomobject]@{ name = $nm; browser_download_url = $u; size = 0; digest = '' })
            }
        }
    }
    if ($sawGtaHubDownload -and -not $seen.ContainsKey('sha256sums.txt')) {
        $firstUrl = ''
        foreach ($a in $merged.ToArray()) {
            $au = [string]$a.browser_download_url
            if ($au -match '^(https?://git\.gtahub\.st/[^/]+/[^/]+/releases/download/[^/]+)/') { $firstUrl = $Matches[1]; break }
        }
        if ($firstUrl) {
            $seen['sha256sums.txt'] = $true
            [void]$merged.Add([pscustomobject]@{ name = 'SHA256SUMS.txt'; browser_download_url = "$firstUrl/SHA256SUMS.txt"; size = 0; digest = '' })
        }
    }
    if ($merged.Count -gt 0) {
        $rel | Add-Member -NotePropertyName assets -NotePropertyValue @($merged.ToArray()) -Force
    } elseif (-not $rel.PSObject.Properties['assets']) {
        $rel | Add-Member -NotePropertyName assets -NotePropertyValue @() -Force
    }
}
function Complete-CodefloeReleases($b, $rels, [string]$kind = 'list', [string]$tag = '') {
    $info = Get-BuildForgeInfo $b
    if (-not $info -or -not $info.IsCodefloe) { return $rels }
    $list = @($rels | Where-Object { $_ })
    if ($list.Count -eq 0) { return $rels }
    $mirrorMap = @{}
    foreach ($m in @(Get-CodefloeGtaHubReleases $info.FullName 50)) {
        if ($m -and $m.tag_name) { $mirrorMap[[string]$m.tag_name] = $m }
    }
    if ($kind -eq 'tag' -and $tag -and -not $mirrorMap.ContainsKey($tag)) {
        $headers = @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/json' }
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $m = Invoke-RestMethod -Uri "https://git.gtahub.st/api/v1/repos/$($info.FullName)/releases/tags/$([uri]::EscapeDataString($tag))" -Headers $headers -TimeoutSec 12
            if ($m -and $m.tag_name) { $mirrorMap[[string]$m.tag_name] = $m }
        } catch { }
    }
    foreach ($r in $list) {
        $mr = $null
        $rtag = [string]$r.tag_name
        if ($rtag -and $mirrorMap.ContainsKey($rtag)) { $mr = $mirrorMap[$rtag] }
        Merge-CodefloeReleaseAssets $r $mr
    }
    return @($list)
}

function Invoke-ReleaseApi($b, [string]$kind = 'list', [string]$tag = '', [int]$limit = 50) {
    $headers = @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/json' }
    $lastErr = $null
    foreach ($url in @(Get-ReleaseCandidateUrls $b $kind $tag $limit)) {
        $hostKey = ''
        try { $hostKey = ([uri]$url).Host.ToLowerInvariant() } catch { }
        if ($hostKey -and $script:deadReleaseHosts -and $script:deadReleaseHosts.ContainsKey($hostKey) -and $script:deadReleaseHosts[$hostKey] -gt (Get-Date)) { continue }
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            # Official non-GitHub forges that are down usually fail on TCP/TLS; keep that wait short so mirrors answer quickly.
            $timeoutSec = if ($hostKey -match '(?i)github\.com$') { 20 } else { 8 }
            $resp = Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec $timeoutSec
            try {
                $info = Get-BuildForgeInfo $b
                if ($info -and $info.IsCodefloe -and $hostKey -notmatch '(?i)(^|\.)git\.gtahub\.st$') {
                    if ($kind -eq 'tag' -and $resp -and -not ($resp -is [System.Array])) {
                        $done = @(Complete-CodefloeReleases $b @($resp) 'tag' $tag)
                        if ($done.Count -gt 0) { return $done[0] }
                        return $resp
                    }
                    return (Complete-CodefloeReleases $b @($resp) $kind $tag)
                }
            } catch { }
            return $resp
        } catch {
            $lastErr = $_.Exception
            $ex = $_.Exception
            $transient = $false
            if ($ex -is [System.Net.WebException]) {
                $st = $ex.Status
                if ($st -in @([System.Net.WebExceptionStatus]::Timeout, [System.Net.WebExceptionStatus]::ConnectFailure, [System.Net.WebExceptionStatus]::NameResolutionFailure, [System.Net.WebExceptionStatus]::SecureChannelFailure, [System.Net.WebExceptionStatus]::TrustFailure, [System.Net.WebExceptionStatus]::SendFailure, [System.Net.WebExceptionStatus]::ConnectionClosed)) { $transient = $true }
            } elseif ([string]$ex.Message -match '(?i)timeout|timed out|connect|SSL|TLS|remote name|resolve|Impossibile') {
                $transient = $true
            }
            if ($transient -and $hostKey -and $hostKey -notmatch '(?i)github\.com$') {
                if (-not $script:deadReleaseHosts) { $script:deadReleaseHosts = @{} }
                $script:deadReleaseHosts[$hostKey] = (Get-Date).AddMinutes(10)
            }
        }
    }
    if ($lastErr) { throw $lastErr }
    return $null
}
function Get-ReleasesUrl($b, [int]$limit = 50) {
    $urls = @(Get-ReleaseCandidateUrls $b 'list' '' $limit)
    if ($urls.Count -gt 0) { return $urls[0] }
    return ''
}
function Get-ReleaseTagUrl($b, [string]$tag) {
    $cands = @(Get-ReleaseApiCandidates $b)
    if ($cands.Count -gt 0) { return "$($cands[0].Base)/repos/$($cands[0].Repo)/releases/tags/$([uri]::EscapeDataString([string]$tag))" }
    return ''
}
function Get-BuildGitHubRepo($b) {
    if (-not $b) { return $null }
    $hostName = [string]$b.repoHost
    if (-not $hostName -and [string]$b.repoUrl -match '^https?://([^/]+)/') { $hostName = $Matches[1] }
    if (-not $hostName) { $hostName = [string]$b.releaseHost }
    if ($hostName -and $hostName -notmatch '(?i)github\.com') { return $null }
    foreach ($c in @([string]$b.updateRepo, [string]$b.repoUrl, [string]$b.sourceRepo)) {
        $s = $c.Trim()
        if (-not $s) { continue }
        if ($s -match '^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)$') {
            $repo = $Matches[2] -replace '\.git$', ''
            return [pscustomobject]@{ Owner = $Matches[1]; Repo = $repo }
        }
        if ($s -match 'github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)') {
            $repo = $Matches[2] -replace '\.git$', ''
            return [pscustomobject]@{ Owner = $Matches[1]; Repo = $repo }
        }
    }
    return $null
}

function Get-NormalizedRepoKey([string]$repo) {
    if (-not $repo) { return '' }
    $s = $repo.Trim()
    $rad = ConvertFrom-RadicleRepo $s
    if ($rad) { return (([string]$rad.Rid).ToLowerInvariant()) }
    if ($s -match '^https?://[^/]+/(.+)$') { $s = $Matches[1] }
    $s = ($s -replace '[?#].*$', '').Trim('/')
    $parts = @($s -split '/' | Where-Object { $_ })
    if ($parts.Count -ge 2) {
        return (($parts[$parts.Count - 2] + '/' + $parts[$parts.Count - 1]) -replace '\.git$', '').ToLowerInvariant()
    }
    return ($s -replace '\.git$', '').ToLowerInvariant()
}

function Get-BuildRepoKeys($b) {
    $keys = New-Object System.Collections.Generic.List[string]
    if (-not $b) { return @() }
    foreach ($k in @('radicleRepo', 'portwatchRepo', 'updateRepo', 'repoUrl', 'sourceRepo')) {
        $p = $b.PSObject.Properties[$k]
        if (-not $p -or -not $p.Value) { continue }
        $n = Get-NormalizedRepoKey ([string]$p.Value)
        if ($n -and -not $keys.Contains($n)) { [void]$keys.Add($n) }
    }
    return @($keys)
}

function Get-RepoStatusVerdict([int]$status, [string]$body) {
    $text = if ($body) { [string]$body } else { '' }
    if ($status -eq 200) {
        if ($text -match '"disabled"\s*:\s*true') { return [pscustomobject]@{ Active = $false; Reason = 'disabled' } }
        return [pscustomobject]@{ Active = $true; Reason = 'ok' }
    }
    if ($status -eq 404) { return [pscustomobject]@{ Active = $false; Reason = 'not_found' } }
    if ($status -eq 410) { return [pscustomobject]@{ Active = $false; Reason = 'removed' } }
    if ($status -eq 451) { return [pscustomobject]@{ Active = $false; Reason = 'blocked' } }
    if ($status -eq 403) {
        if ($text -match '(?i)Repository access blocked|DMCA|takedown|repository (?:has been )?disabled') {
            return [pscustomobject]@{ Active = $false; Reason = 'blocked' }
        }
        return [pscustomobject]@{ Active = $true; Reason = 'unknown' }
    }
    return [pscustomobject]@{ Active = $true; Reason = 'unknown' }
}

function Get-BuildRemovedReasonText([string]$reason) {
    switch ([string]$reason) {
        'not_found' { return (T 'log.buildRemovedReasonNotFound') }
        'blocked' { return (T 'log.buildRemovedReasonBlocked') }
        'disabled' { return (T 'log.buildRemovedReasonDisabled') }
        'removed' { return (T 'log.buildRemovedReasonRemoved') }
        default { return (T 'log.buildRemovedReasonNotFound') }
    }
}

function Get-RepoCheckResult($item) {
    $status = 0
    $body = ''
    try {
        $resp = $item.Task.Result
        $status = [int]$resp.StatusCode
        try { $body = [string]$resp.Content.ReadAsStringAsync().Result } catch { }
        try { $resp.Dispose() } catch { }
    } catch {
        return [pscustomobject]@{ Id = $item.Id; Name = $item.Name; Owner = $item.Owner; Repo = $item.Repo; Accessible = $true; Reason = 'network'; Status = 0 }
    }
    if ($body.Length -gt 4000) { $body = $body.Substring(0, 4000) }
    $v = Get-RepoStatusVerdict $status $body
    return [pscustomobject]@{ Id = $item.Id; Name = $item.Name; Owner = $item.Owner; Repo = $item.Repo; Accessible = [bool]$v.Active; Reason = [string]$v.Reason; Status = $status }
}

function Get-BuildForgeCheck($b) {
    if (-not $b) { return $null }
    if ($b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled) { return $null }
    # Builds backed by a Radicle repository (rad:z...) are never dropped because another forge host is unreachable.
    if ($b.PSObject.Properties['radicleRepo'] -and $b.radicleRepo) { return $null }
    $info = Get-BuildForgeInfo $b
    if (-not $info) { return $null }
    if ($info.IsGitHub) {
        return [pscustomobject]@{ Owner = $info.Owner; Repo = $info.Repo; Host = 'github.com'; Url = "https://api.github.com/repos/$($info.Owner)/$($info.Repo)" }
    }
    return [pscustomobject]@{ Owner = $info.Owner; Repo = $info.Repo; Host = $info.Host; Url = "https://$($info.Host)/api/v1/repos/$($info.Owner)/$($info.Repo)" }
}

function Start-NativeBuildAvailabilityCheck {
    if ($script:repoCheckTasks -and @($script:repoCheckTasks).Count -gt 0) { return }
    $checks = @()
    foreach ($prop in @($script:cfg.builds.PSObject.Properties)) {
        $b = $prop.Value
        if (-not $b -or ($b.custom -and -not $b.autoNative)) { continue }
        if ($b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled) { continue }
        $repo = Get-BuildForgeCheck $b
        if ($repo) {
            $checks += [pscustomobject]@{ Id = [string]$prop.Name; Name = [string]$b.name; Owner = $repo.Owner; Repo = $repo.Repo; Url = $repo.Url; Task = $null }
        }
    }
    if ($checks.Count -eq 0) { return }
    $client = $null
    try {
        Add-Type -AssemblyName System.Net.Http -ErrorAction SilentlyContinue
        $client = New-Object System.Net.Http.HttpClient
        $client.Timeout = [TimeSpan]::FromSeconds(10)
        $client.DefaultRequestHeaders.UserAgent.ParseAdd('Spectre-Launcher-VI')
        $client.DefaultRequestHeaders.Accept.ParseAdd('application/vnd.github+json')
        $tasks = @()
        foreach ($c in $checks) {
            try {
                $c.Task = $client.GetAsync($c.Url)
                $tasks += $c
            } catch { }
        }
        if ($tasks.Count -eq 0) { try { $client.Dispose() } catch { }; return }
        $script:repoCheckClient = $client
        $script:repoCheckTasks = $tasks
        $script:repoCheckStarted = Get-Date
        Add-LogT 'log.repoCheckStart'
        if ($script:repoCheckTimer) { $script:repoCheckTimer.Start() }
    } catch {
        try { if ($client) { $client.Dispose() } } catch { }
        $script:repoCheckTasks = @()
        $script:repoCheckClient = $null
    }
}

function Apply-InactiveBuildRemovals($results) {
    $removedNames = @()
    $changed = $false
    if (-not $script:cfg.PSObject.Properties['removedBuilds'] -or $null -eq $script:cfg.removedBuilds) {
        $script:cfg | Add-Member -NotePropertyName removedBuilds -NotePropertyValue ([pscustomobject]@{}) -Force
    }
    foreach ($r in @($results)) {
        if (-not $r -or $r.Accessible) { continue }
        $prop = $script:cfg.builds.PSObject.Properties[[string]$r.Id]
        if (-not $prop) { continue }
        $b = $prop.Value
        if ($b.custom -and -not $b.autoNative) { continue }
        if ($b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled) { continue }
        $curRepo = ([string]$b.updateRepo).Trim().ToLowerInvariant()
        $resRepo = ("$($r.Owner)/$($r.Repo)").ToLowerInvariant()
        if ($curRepo -and $curRepo -ne $resRepo) { continue }
        $reasonText = Get-BuildRemovedReasonText ([string]$r.Reason)
        $removedNames += "$($b.name) ($reasonText)"
        $script:cfg.removedBuilds | Add-Member -NotePropertyName ([string]$r.Id) -NotePropertyValue ([pscustomobject]@{
            name = [string]$b.name
            repo = "$($r.Owner)/$($r.Repo)"
            reason = [string]$r.Reason
            status = [int]$r.Status
            at = (Get-Date).ToString('o')
        }) -Force
        $script:cfg.builds.PSObject.Properties.Remove([string]$r.Id)
        Add-LogT 'log.buildRemovedInactive' @($b.name, $reasonText)
        $changed = $true
    }
    if (-not $changed) { return }
    if (@($script:cfg.builds.PSObject.Properties).Count -eq 0) {
        $script:cfg.selectedBuild = ''
        $script:buildId = ''
    } elseif (-not $script:cfg.builds.PSObject.Properties[[string]$script:buildId]) {
        $names = @($script:cfg.builds.PSObject.Properties.Name)
        $vendor = ''
        try { $vendor = Get-DetectedGpuVendor } catch { }
        $pref = if ($vendor -eq 'nvidia') { @('vodka', 'vodkardna') } elseif ($vendor -eq 'amd') { @('vodkardna', 'vodka') } else { @('vodkardna', 'vodka') }
        $next = ''
        foreach ($id in $pref) { if ($names -contains $id) { $next = $id; break } }
        if (-not $next -and $names.Count -gt 0) { $next = [string]$names[0] }
        $script:buildId = $next
        $script:cfg.selectedBuild = $next
    }
    Save-Config
    try { Update-DefaultBuildList } catch { }
    try { Update-CustomList } catch { }
    try { Update-BuildButtons } catch { }
    try { Update-Status } catch { }
    try { Refresh-LaunchOptions } catch { }
    try { Update-ModMenuState } catch { }
    if ($removedNames.Count -gt 0) {
        Show-Notification (T 'app.title') ((T 'msg.buildRemovedInactive') -f ($removedNames -join ', ')) 'warning' 14
    }
}

function Update-NativeBuildAvailabilityCheck {
    if (-not $script:repoCheckTasks -or @($script:repoCheckTasks).Count -eq 0) {
        if ($script:repoCheckTimer) { $script:repoCheckTimer.Stop() }
        return
    }
    $elapsed = if ($script:repoCheckStarted) { ((Get-Date) - $script:repoCheckStarted).TotalSeconds } else { 99 }
    $allDone = $true
    foreach ($t in @($script:repoCheckTasks)) {
        if (-not $t.Task -or -not $t.Task.IsCompleted) { $allDone = $false; break }
    }
    if (-not $allDone -and $elapsed -lt 12) { return }
    $results = @()
    foreach ($t in @($script:repoCheckTasks)) {
        if ($t.Task -and $t.Task.IsCompleted) {
            try { $results += Get-RepoCheckResult $t } catch { }
        }
    }
    $script:repoCheckTasks = @()
    if ($script:repoCheckTimer) { $script:repoCheckTimer.Stop() }
    try {
        if ($script:repoCheckClient) {
            $script:repoCheckClient.CancelPendingRequests()
            $script:repoCheckClient.Dispose()
        }
    } catch { }
    $script:repoCheckClient = $null
    if ($results.Count -gt 0) { Apply-InactiveBuildRemovals $results }
}

function Convert-PortWatchNumber($v) {
    if ($null -eq $v -or "$v" -eq '') { return $null }
    try { return [double]::Parse(([string]$v).Replace(',', '.'), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture) } catch { }
    try { return [double]$v } catch { return $null }
}

function Get-PortWatchReachedLabel([string]$reached) {
    switch ([string]$reached) {
        'playable' { return (T 'build.reachedPlayable') }
        'complete' { return (T 'build.reachedComplete') }
        'world' { return (T 'build.reachedWorld') }
        'menu' { return (T 'build.reachedMenu') }
        'boots' { return (T 'build.reachedBoots') }
        'loads' { return (T 'build.reachedLoads') }
        default { return (T 'build.reachedGroundwork') }
    }
}

function Get-PortWatchSupportTags($v, $eff, [string]$repo) {
    $gpus = @()
    $os = @()
    if ($eff) {
        foreach ($g in @($eff.gpu)) {
            if ($g) { $gpus += ([string]$g).Trim().ToUpperInvariant() }
        }
    }
    if ($v.byVendor) {
        foreach ($p in @($v.byVendor.PSObject.Properties)) {
            $rep = 0
            try { $rep = [int]$p.Value.reports } catch { }
            if ($rep -gt 0) { $gpus += ([string]$p.Name).Trim().ToUpperInvariant() }
        }
    }
    $desc = ''
    if ($eff) {
        $desc = ([string]$eff.summary + ' ' + (@($eff.highlights) -join ' ') + ' ' + [string]$eff.target)
    }
    $hintAll = ([string]$v.name + ' ' + $repo + ' ' + $desc)
    if ($hintAll -match '(?i)\bIntel\b|Intel Arc') { $gpus += 'INTEL' }
    $gpus = @($gpus | Where-Object { $_ -in @('AMD', 'NVIDIA', 'INTEL') } | Sort-Object -Unique)
    if ($gpus.Count -eq 0) {
        if ($hintAll -match '(?i)amd|radeon|rdna|\brx\s*[0-9]') { $gpus += 'AMD' }
        if ($hintAll -match '(?i)nvidia|geforce|\brtx\b|\bgtx\b|cuda|dlss') { $gpus += 'NVIDIA' }
        if ($gpus.Count -eq 0) { $gpus = @('AMD', 'NVIDIA') }
    }
    if ($v.byOs) {
        foreach ($p in @($v.byOs.PSObject.Properties)) {
            $rep = 0
            try { $rep = [int]$p.Value.reports } catch { }
            if ($rep -gt 0) {
                $nm = [string]$p.Name
                if ($nm -match '(?i)windows') { $os += 'Windows' }
                elseif ($nm -match '(?i)linux') { $os += 'Linux' }
                elseif ($nm -match '(?i)mac') { $os += 'macOS' }
            }
        }
    }
    $os = @($os | Sort-Object -Unique)
    if ($os.Count -eq 0) { $os = @('Windows') }
    if (($hintAll -match '(?i)\blinux\b') -and ($os -notcontains 'Linux')) { $os += 'Linux' }
    return @{ Gpus = @($gpus); Os = @($os) }
}

function Get-PortWatchEntryForBuild($b) {
    if (-not $b) { return $null }
    foreach ($key in @(Get-BuildRepoKeys $b)) {
        if ($key -and $script:portwatchByRepo.ContainsKey($key)) { return $script:portwatchByRepo[$key] }
    }
    if ($b.PSObject.Properties['portwatchScore'] -and $null -ne $b.portwatchScore) {
        return [pscustomobject]@{
            Id = [string]$b.portwatchId
            Name = [string]$b.name
            Repo = [string]$b.portwatchRepo
            Score = $b.portwatchScore
            Reached = [string]$b.portwatchReached
            Testers = if ($b.PSObject.Properties['portwatchTesters']) { [int]$b.portwatchTesters } else { 0 }
            Rank = if ($b.PSObject.Properties['portwatchRank']) { [int]$b.portwatchRank } else { 0 }
            Gpus = if ($b.PSObject.Properties['gpuSupports']) { @($b.gpuSupports) } else { @() }
            Os = if ($b.PSObject.Properties['osSupports']) { @($b.osSupports) } else { @() }
            Description = if ($b.PSObject.Properties['description']) { [string]$b.description } else { '' }
        }
    }
    return $null
}

function Get-BuildSupportTags($b) {
    if (-not $b) { return @{ Gpus = @(); Os = @() } }
    if ($b.PSObject.Properties['gpuSupports'] -and $b.gpuSupports) {
        $g = @($b.gpuSupports | ForEach-Object { ([string]$_).ToUpperInvariant() })
        $o = if ($b.PSObject.Properties['osSupports'] -and $b.osSupports) { @($b.osSupports | ForEach-Object { [string]$_ }) } else { @('Windows') }
        return @{ Gpus = @($g); Os = @($o) }
    }
    $pw = Get-PortWatchEntryForBuild $b
    if ($pw -and @($pw.Gpus).Count -gt 0) {
        $g = @($pw.Gpus | ForEach-Object { ([string]$_).ToUpperInvariant() })
        $o = @($pw.Os | ForEach-Object { [string]$_ })
        if ($o.Count -eq 0) { $o = @('Windows') }
        return @{ Gpus = @($g); Os = @($o) }
    }
    $gpus = @()
    if ($b.gpuAssets) { $gpus = @('AMD', 'NVIDIA') }
    elseif ([string]$b.installer -eq 'minixs') { $gpus = @('AMD', 'NVIDIA') }
    elseif ([string]$b.requiresGpu -eq 'nvidia' -or [string]$b.gpuVendor -eq 'nvidia') { $gpus = @('NVIDIA') }
    elseif ([string]$b.requiresGpu -eq 'amd' -or [string]$b.gpuVendor -eq 'amd') { $gpus = @('AMD') }
    elseif ($b.gpuSwitch) { $gpus = @('AMD', 'NVIDIA') }
    else { $gpus = @('AMD', 'NVIDIA') }
    return @{ Gpus = @($gpus | Sort-Object -Unique); Os = @('Windows') }
}

function Test-BuildMatchesFilters($b) {
    $tags = Get-BuildSupportTags $b
    if ($script:filterGpus.Count -gt 0) {
        $ok = $false
        foreach ($g in @($tags.Gpus)) { if ($script:filterGpus -contains ([string]$g).ToUpperInvariant()) { $ok = $true; break } }
        if (-not $ok) { return $false }
    }
    if ($script:filterOs.Count -gt 0) {
        $ok = $false
        foreach ($o in @($tags.Os)) { if ($script:filterOs -contains [string]$o) { $ok = $true; break } }
        if (-not $ok) { return $false }
    }
    return $true
}

function Update-BuildFilterButtons {
    $on = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#33FF3D8B')
    $off = [System.Windows.Media.Brushes]::Transparent
    $pairs = @(
        @('BtnFilterAmd', 'AMD'), @('BtnFilterNvidia', 'NVIDIA'), @('BtnFilterIntel', 'INTEL'),
        @('BtnFilterWindows', 'Windows'), @('BtnFilterLinux', 'Linux')
    )
    foreach ($p in $pairs) {
        $btn = $ui[$p[0]]
        if (-not $btn) { continue }
        $v = $p[1]
        $active = if ($p[1] -in @('AMD', 'NVIDIA', 'INTEL')) { $script:filterGpus -contains $v } else { $script:filterOs -contains $v }
        $btn.Background = if ($active) { $on } else { $off }
        $btn.Foreground = if ($active) { [System.Windows.Media.Brushes]::White } else { [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CFCBE6') }
    }
    if ($ui.BtnFilterAll) {
        $none = ($script:filterGpus.Count -eq 0 -and $script:filterOs.Count -eq 0)
        $ui.BtnFilterAll.Background = if ($none) { $on } else { $off }
        $ui.BtnFilterAll.Foreground = if ($none) { [System.Windows.Media.Brushes]::White } else { [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CFCBE6') }
    }
}

function Toggle-BuildFilter([string]$kind, [string]$value) {
    if ($kind -eq 'gpu') {
        if ($script:filterGpus -contains $value) { $script:filterGpus = @($script:filterGpus | Where-Object { $_ -ne $value }) }
        else { $script:filterGpus = @($script:filterGpus + $value) }
    } else {
        if ($script:filterOs -contains $value) { $script:filterOs = @($script:filterOs | Where-Object { $_ -ne $value }) }
        else { $script:filterOs = @($script:filterOs + $value) }
    }
    Update-BuildFilterButtons
    Update-DefaultBuildList
}

function Add-PortWatchBuild($cand) {
    if (-not $cand) { return $false }
    $candKey = Get-NormalizedRepoKey ([string]$cand.Repo)
    foreach ($p in @($script:cfg.builds.PSObject.Properties)) {
        if ($candKey -and (@(Get-BuildRepoKeys $p.Value) -contains $candKey)) { return $false }
    }
    if ($script:cfg.PSObject.Properties['removedBuilds'] -and $script:cfg.removedBuilds) {
        foreach ($rp in @($script:cfg.removedBuilds.PSObject.Properties)) {
            if ($rp.Value -and $candKey -and ((Get-NormalizedRepoKey ([string]$rp.Value.repo)) -eq $candKey)) { return $false }
        }
    }
    $raw = [string]$cand.Id
    $slug = 'pw-' + (($raw.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-'))
    if ($slug -eq 'pw-') { $slug = 'pw-build' }
    if ($slug.Length -gt 42) { $slug = $slug.Substring(0, 42).TrimEnd('-') }
    $key = $slug
    $n = 2
    while ($script:cfg.builds.PSObject.Properties[$key]) { $key = "$slug-$n"; $n++ }
    $vendor = 'amd'
    try {
        $det = Get-DetectedGpuVendor
        if ($det) { $vendor = $det }
        if (@($cand.Gpus).Count -gt 0 -and @($cand.Gpus) -notcontains ([string]$vendor).ToUpperInvariant()) {
            if (@($cand.Gpus) -contains 'AMD') { $vendor = 'amd' }
            elseif (@($cand.Gpus) -contains 'NVIDIA') { $vendor = 'nvidia' }
            else { $vendor = ([string]@($cand.Gpus)[0]).ToLowerInvariant() }
        }
    } catch { }
    $radCand = ConvertFrom-RadicleRepo ([string]$cand.Repo)
    $forgeInfo = if ($radCand) { $null } else { ConvertTo-ForgeRepoInfo ([string]$cand.Repo) }
    $procName = if ($forgeInfo) { $forgeInfo.Repo } else { (($cand.Repo -split '/') | Select-Object -Last 1) }
    if ($radCand) { $procName = 'rad-' + (($radCand.Rid -replace '[^A-Za-z0-9]', '').Substring(0, [Math]::Min(8, (($radCand.Rid -replace '[^A-Za-z0-9]', '')).Length))) }
    $forgeUrl = if ($forgeInfo) { $forgeInfo.WebUrl } else { "https://github.com/$($cand.Repo)" }
    $forgeRepo = if ($forgeInfo) { $forgeInfo.FullName } else { [string]$cand.Repo }
    $obj = [pscustomobject]@{
        name = [string]$cand.Name
        custom = $true
        showInNative = $true
        autoNative = $true
        portwatchId = [string]$cand.Id
        portwatchRepo = [string]$cand.Repo
        portwatchScore = [double]$cand.Score
        portwatchReached = [string]$cand.Reached
        portwatchTesters = [int]$cand.Testers
        portwatchRank = [int]$cand.Rank
        description = [string]$cand.Description
        gpuSupports = @($cand.Gpus)
        osSupports = @($cand.Os)
        repoUrl = $forgeUrl
        repo = "builds\portwatch\$key"
        manifest = ''
        exe = ''
        process = [string]$procName
        home = "data\portwatch\$key"
        cache = 'cache'
        data = 'data'
        buildInfo = "builds\portwatch\$key\build-info.txt"
        launchMode = 'exe'
        launchScript = ''
        closeScript = ''
        launchArgs = ''
        updateRepo = $forgeRepo
        cargoPackage = ''
        translate = $false
        warm = $false
        precompiled = $true
        channel = 'stable'
        gpuVendor = $vendor
        gpuSwitch = $false
        saveFamily = 'victory'
        console = 'series-s'
        assetFilter = ''
        envData = $true
        telemetry = $true
        version = ''
    }
    if ($radCand) {
        $obj.repoUrl = [string]$cand.Repo
        $obj.updateRepo = ''
        $obj | Add-Member -NotePropertyName radicleRepo -NotePropertyValue ([string]$cand.Repo) -Force
    } elseif ($forgeInfo -and -not $forgeInfo.IsGitHub) {
        $obj | Add-Member -NotePropertyName repoHost -NotePropertyValue $forgeInfo.Host -Force
        $obj | Add-Member -NotePropertyName releaseHost -NotePropertyValue $forgeInfo.Host -Force
    }
    $script:cfg.builds | Add-Member -NotePropertyName $key -NotePropertyValue $obj -Force
    return $true
}

function Start-PortWatchSync {
    if ($script:pwStage -ne 0) { return }
    try {
        Add-Type -AssemblyName System.Net.Http -ErrorAction SilentlyContinue
        $client = New-Object System.Net.Http.HttpClient
        $client.Timeout = [TimeSpan]::FromSeconds(20)
        $client.DefaultRequestHeaders.UserAgent.ParseAdd('Spectre-Launcher-VI')
        $client.DefaultRequestHeaders.Accept.ParseAdd('application/json')
        $t1 = $client.GetAsync('https://portwatch-vi.xyz/data/community.json')
        $t2 = $client.GetAsync('https://portwatch-vi.xyz/data/tracker.json')
        $t3 = $client.GetAsync('https://portwatch-vi.xyz/api/lab/builds')
        $t4 = $client.GetAsync('https://portwatch-vi.xyz/api/mods')
        $script:pwClient = $client
        $script:pwTasks = @($t1, $t2, $t3, $t4)
        $script:pwStage = 1
        $script:pwStarted = Get-Date
        Add-LogT 'log.portwatchStart'
        if ($script:pwTimer) { $script:pwTimer.Start() }
    } catch {
        try { if ($client) { $client.Dispose() } } catch { }
        $script:pwStage = 0
        $script:pwTasks = @()
        $script:pwClient = $null
    }
}

function Update-PortWatchSync {
    if ($script:pwStage -eq 0) {
        if ($script:pwTimer) { $script:pwTimer.Stop() }
        return
    }
    if ($script:pwStage -eq 1) {
        $elapsed = if ($script:pwStarted) { ((Get-Date) - $script:pwStarted).TotalSeconds } else { 99 }
        $done = $true
        foreach ($t in @($script:pwTasks)) { if (-not $t -or -not $t.IsCompleted) { $done = $false; break } }
        if (-not $done -and $elapsed -lt 18) { return }
        $pwTaskList = @($script:pwTasks)
        $communityJson = ''
        $trackerJson = ''
        $apiBuildsJson = ''
        $modsJson = ''
        foreach ($idx in @(0, 1, 2, 3)) {
            if ($pwTaskList.Count -le $idx) { continue }
            $t = $pwTaskList[$idx]
            try {
                if ($t -and $t.IsCompleted -and $t.Result.IsSuccessStatusCode) {
                    $body = [string]$t.Result.Content.ReadAsStringAsync().Result
                    if ($idx -eq 0) { $communityJson = $body }
                    elseif ($idx -eq 1) { $trackerJson = $body }
                    elseif ($idx -eq 2) { $apiBuildsJson = $body }
                    elseif ($idx -eq 3) { $modsJson = $body }
                }
            } catch { }
        }
        if ($modsJson) {
            if (Import-PortWatchModsJson $modsJson) {
                Save-PortWatchModsCache $modsJson
            }
        }
        if ($apiBuildsJson) {
            try {
                $bc = Join-Path $root 'cache'
                New-Item -ItemType Directory -Force -Path $bc | Out-Null
                [IO.File]::WriteAllText((Join-Path $bc 'portwatch-builds.json'), $apiBuildsJson, (New-Object Text.UTF8Encoding($false)))
            } catch { }
        }
        if (-not $communityJson) {
            Add-LogT 'log.portwatchFail' @('community.json')
            try { [void](Sync-PortWatchModUpdates) } catch { }
            if ($script:pwTimer) { $script:pwTimer.Stop() }
            try { if ($script:pwClient) { $script:pwClient.Dispose() } } catch { }
            $script:pwClient = $null; $script:pwTasks = @(); $script:pwStage = 0
            return
        }
        $comm = $null; $trk = $null
        try { $comm = $communityJson | ConvertFrom-Json } catch { Add-LogT 'log.portwatchFail' @($_.Exception.Message); if ($script:pwTimer) { $script:pwTimer.Stop() }; try { [void](Sync-PortWatchModUpdates) } catch { }; $script:pwStage = 0; try { if ($script:pwClient) { $script:pwClient.Dispose() } } catch { }; $script:pwClient = $null; $script:pwTasks = @(); return }
        if ($trackerJson) { try { $trk = $trackerJson | ConvertFrom-Json } catch { } }
        $apiBuildMap = @{}
        if ($apiBuildsJson) {
            try {
                $abData = $apiBuildsJson | ConvertFrom-Json
                foreach ($ab in @($abData.builds)) {
                    if ($ab -and $ab.id) { $apiBuildMap[[string]$ab.id] = $ab }
                }
            } catch { }
        }
        $nukedSet = @{}
        $efforts = @{}
        if ($trk) {
            foreach ($n in @($trk.nukedBuilds)) {
                if ($n.lab) { $nukedSet[[string]$n.lab] = $true }
                if ($n.effort) { $nukedSet[[string]$n.effort] = $true }
            }
            foreach ($e in @($trk.efforts)) {
                if ($e.id) { $efforts[[string]$e.id] = $e }
            }
        }
        $allEntries = @()
        $script:portwatchByRepo = @{}
        foreach ($prop in @($comm.builds.PSObject.Properties)) {
            $id = [string]$prop.Name
            $v = $prop.Value
            $ab = $null
            if ($apiBuildMap.ContainsKey($id)) { $ab = $apiBuildMap[$id] }
            $repoStr = [string]$v.repo
            if (-not (ConvertFrom-RadicleRepo $repoStr) -and -not (ConvertTo-ForgeRepoInfo $repoStr)) {
                $abRepo = if ($ab) { [string]$ab.repo } else { '' }
                if ($abRepo -and ((ConvertFrom-RadicleRepo $abRepo) -or (ConvertTo-ForgeRepoInfo $abRepo))) { $repoStr = $abRepo }
                else { continue }
            }
            $eff = $null
            $eid = if ($v.effortId) { [string]$v.effortId } else { $id }
            if ($efforts.ContainsKey($eid)) { $eff = $efforts[$eid] }
            $tags = Get-PortWatchSupportTags $v $eff $repoStr
            if ($ab -and $ab.about) {
                $ag = @(); $ao = @()
                foreach ($g in @($ab.about.gpus)) {
                    $u = ([string]$g).Trim().ToUpperInvariant()
                    if ($u -match 'AMD|RADEON') { $ag += 'AMD' }
                    elseif ($u -match 'NVIDIA') { $ag += 'NVIDIA' }
                    elseif ($u -match 'INTEL') { $ag += 'INTEL' }
                }
                foreach ($pl in @($ab.about.platforms)) {
                    $pstr = [string]$pl
                    if ($pstr -match '(?i)windows') { $ao += 'Windows' }
                    elseif ($pstr -match '(?i)linux') { $ao += 'Linux' }
                    elseif ($pstr -match '(?i)mac') { $ao += 'macOS' }
                }
                if ($ag.Count -gt 0) { $tags.Gpus = @(@($tags.Gpus) + @($ag) | Where-Object { $_ } | Sort-Object -Unique) }
                if ($ao.Count -gt 0) { $tags.Os = @(@($tags.Os) + @($ao) | Where-Object { $_ } | Sort-Object -Unique) }
            }
            $score = $null
            if ($v.lab -and $null -ne $v.lab.score) { $score = Convert-PortWatchNumber $v.lab.score }
            if ($null -eq $score) { $score = Convert-PortWatchNumber $v.siteScore }
            if ($null -eq $score) { $score = 0.0 }
            $reached = if ($v.lab) { [string]$v.lab.reached } else { '' }
            $desc = ''
            if ($eff) { $desc = [string]$eff.summary }
            if (-not $desc -and $ab -and $ab.about -and $ab.about.body) {
                $bd = ([string]$ab.about.body -replace "`r", '')
                $firstLine = @($bd -split "`n" | Where-Object { $_.Trim() } | Select-Object -First 1) | Select-Object -First 1
                if ($firstLine) { $desc = ([string]$firstLine -replace '^[#>*_\-\s]+', '') }
            }
            if (-not $desc) { $desc = T 'build.portwatchDesc' }
            $desc = (($desc -replace '\s+', ' ').Trim())
            if ($desc.Length -gt 220) { $desc = $desc.Substring(0, 217) + '...' }
            $testers = 0
            try { $testers = [int]$v.testers } catch { }
            $status = if ($v.status) { [string]$v.status } else { 'testing' }
            $nameVal = if ($v.name) { [string]$v.name } elseif ($ab -and $ab.name) { [string]$ab.name } else { $id }
            if ($ab) {
                if ($ab.status) { $status = [string]$ab.status }
                try { $at = [int]$ab.testers; if ($at -gt 0) { $testers = $at } } catch { }
            }
            $entryObj = [pscustomobject]@{
                Id = $id
                EffortId = $eid
                Name = $nameVal
                Repo = $repoStr
                Status = $status
                Score = [double]$score
                Reached = $reached
                Testers = $testers
                Rank = 0
                Gpus = @($tags.Gpus)
                Os = @($tags.Os)
                Description = $desc
            }
            $pwKey = Get-NormalizedRepoKey $repoStr
            if ($pwKey) { $script:portwatchByRepo[$pwKey] = $entryObj }
            $limitedKey = $repoStr.ToLowerInvariant()
            if ($limitedKey -and -not $script:portwatchByRepo.ContainsKey($limitedKey)) { $script:portwatchByRepo[$limitedKey] = $entryObj }
            $allEntries += $entryObj
        }
        $ranked = @($allEntries | Where-Object { $_.Status -eq 'testing' -and -not $nukedSet.ContainsKey($_.Id) } | Sort-Object @{Expression={ -$_.Score }}, @{Expression={ -$_.Testers }})
        $rank = 1
        foreach ($r in $ranked) { $r.Rank = $rank; $rank++ }
        # Refresh PortWatch metadata/tags on existing builds (GPU/OS support, score, testers, rank).
        try {
            $pwCfgChanged = $false
            $detGpu = ''
            try { $detGpu = (Get-DetectedGpuVendor).ToUpperInvariant() } catch { }
            foreach ($bp in @($script:cfg.builds.PSObject.Properties)) {
                $bld = $bp.Value
                if (-not $bld -or -not $bld.custom) { continue }
                $pid0 = if ($bld.PSObject.Properties['portwatchId']) { [string]$bld.portwatchId } else { '' }
                $prepo = if ($bld.PSObject.Properties['portwatchRepo']) { ([string]$bld.portwatchRepo).ToLowerInvariant() } else { '' }
                $prepoKey = if ($prepo) { Get-NormalizedRepoKey $prepo } else { '' }
                if (-not $pid0 -and -not $prepo) { continue }
                $ent = $null
                foreach ($r0 in $allEntries) {
                    if (($pid0 -and $r0.Id -eq $pid0) -or ($prepo -and (([string]$r0.Repo).ToLowerInvariant() -eq $prepo -or ($prepoKey -and (Get-NormalizedRepoKey ([string]$r0.Repo)) -eq $prepoKey)))) { $ent = $r0; break }
                }
                if (-not $ent) { continue }
                $newGpus = @($ent.Gpus | Where-Object { $_ } | ForEach-Object { ([string]$_).ToUpperInvariant() } | Sort-Object -Unique)
                if ($newGpus.Count -gt 0) {
                    $oldGpus = @()
                    if ($bld.PSObject.Properties['gpuSupports'] -and $bld.gpuSupports) { $oldGpus = @($bld.gpuSupports | ForEach-Object { ([string]$_).ToUpperInvariant() } | Sort-Object -Unique) }
                    if (($oldGpus -join '+') -ne ($newGpus -join '+')) {
                        $bld | Add-Member -NotePropertyName gpuSupports -NotePropertyValue $newGpus -Force
                        $pwCfgChanged = $true
                    }
                    $curVendor = ([string]$bld.gpuVendor).ToLowerInvariant()
                    if ($detGpu -and ($newGpus -contains $detGpu)) {
                        if ($curVendor -ne $detGpu.ToLowerInvariant()) {
                            $bld | Add-Member -NotePropertyName gpuVendor -NotePropertyValue $detGpu.ToLowerInvariant() -Force
                            $pwCfgChanged = $true
                        }
                    } elseif ($newGpus -notcontains $curVendor.ToUpperInvariant()) {
                        $firstV = ([string]($newGpus | Select-Object -First 1)).ToLowerInvariant()
                        if ($firstV -and $curVendor -ne $firstV) {
                            $bld | Add-Member -NotePropertyName gpuVendor -NotePropertyValue $firstV -Force
                            $pwCfgChanged = $true
                        }
                    }
                }
                $newOs = @($ent.Os | Where-Object { $_ } | Sort-Object -Unique)
                if ($newOs.Count -gt 0) {
                    $oldOs = @()
                    if ($bld.PSObject.Properties['osSupports'] -and $bld.osSupports) { $oldOs = @($bld.osSupports | Sort-Object -Unique) }
                    if (($oldOs -join '+') -ne ($newOs -join '+')) {
                        $bld | Add-Member -NotePropertyName osSupports -NotePropertyValue $newOs -Force
                        $pwCfgChanged = $true
                    }
                }
                foreach ($pair in @(@('portwatchScore', [double]$ent.Score), @('portwatchTesters', [int]$ent.Testers), @('portwatchRank', [int]$ent.Rank))) {
                    $fld = [string]$pair[0]
                    $val = $pair[1]
                    if ($bld.PSObject.Properties[$fld] -and $null -ne $bld.$fld) {
                        if ([double]$bld.$fld -ne [double]$val) {
                            $bld | Add-Member -NotePropertyName $fld -NotePropertyValue $val -Force
                            $pwCfgChanged = $true
                        }
                    }
                }
                if ($bld.PSObject.Properties['portwatchReached'] -and ([string]$bld.portwatchReached -ne [string]$ent.Reached)) {
                    $bld | Add-Member -NotePropertyName portwatchReached -NotePropertyValue ([string]$ent.Reached) -Force
                    $pwCfgChanged = $true
                }
            }
            if ($pwCfgChanged) { try { Save-Config } catch { } }
        } catch { }
        try { Update-DefaultBuildList } catch { }
        try { Update-CustomList } catch { }
        try { Update-BuildFilterButtons } catch { }
        try { [void](Sync-PortWatchModUpdates) } catch { }
        $candidates = @()
        foreach ($r in $ranked) {
            if ($r.Testers -lt 25) { continue }
            if ($nukedSet.ContainsKey($r.Id)) { continue }
            $eff = $null
            if ($efforts.ContainsKey([string]$r.EffortId)) { $eff = $efforts[[string]$r.EffortId] }
            if ($eff) {
                if ($eff.nuked) { continue }
                $missing = $false
                try { $missing = [bool]$eff.stats.missing } catch { }
                if ($missing) { continue }
            }
            $candKey = Get-NormalizedRepoKey ([string]$r.Repo)
            $exists = $false
            foreach ($p in @($script:cfg.builds.PSObject.Properties)) {
                if ($candKey -and (@(Get-BuildRepoKeys $p.Value) -contains $candKey)) { $exists = $true; break }
            }
            if ($exists) { continue }
            if ($script:cfg.PSObject.Properties['removedBuilds'] -and $script:cfg.removedBuilds) {
                foreach ($rp in @($script:cfg.removedBuilds.PSObject.Properties)) {
                    if ($rp.Value -and $candKey -and ((Get-NormalizedRepoKey ([string]$rp.Value.repo)) -eq $candKey)) { $exists = $true; break }
                }
            }
            if ($exists) { continue }
            $candidates += $r
        }
        $script:pwChecks = @()
        if ($candidates.Count -eq 0) {
            if ($script:pwTimer) { $script:pwTimer.Stop() }
            try { if ($script:pwClient) { $script:pwClient.Dispose() } } catch { }
            $script:pwClient = $null; $script:pwTasks = @(); $script:pwStage = 0
            return
        }
        $client2 = $null
        try {
            $client2 = New-Object System.Net.Http.HttpClient
            $client2.Timeout = [TimeSpan]::FromSeconds(10)
            $client2.DefaultRequestHeaders.UserAgent.ParseAdd('Spectre-Launcher-VI')
            $checks = @()
            foreach ($c in $candidates) {
                $radCand = ConvertFrom-RadicleRepo ([string]$c.Repo)
                if ($radCand) {
                    $checks += [pscustomobject]@{ Candidate = $c; Task = $null; Radicle = $radCand }
                    continue
                }
                try {
                    $forgeInfo = ConvertTo-ForgeRepoInfo ([string]$c.Repo)
                    $checkUrl = if ($forgeInfo) {
                        if ($forgeInfo.IsGitHub) { "https://github.com/$($forgeInfo.FullName)" }
                        else { "https://$($forgeInfo.Host)/api/v1/repos/$($forgeInfo.FullName)" }
                    } else { "https://github.com/$($c.Repo)" }
                    $method = if ($forgeInfo -and -not $forgeInfo.IsGitHub) { [System.Net.Http.HttpMethod]::Get } else { [System.Net.Http.HttpMethod]::Head }
                    $req = New-Object System.Net.Http.HttpRequestMessage($method, $checkUrl)
                    $task = $client2.SendAsync($req)
                    $checks += [pscustomobject]@{ Candidate = $c; Task = $task }
                } catch { }
            }
            try { if ($script:pwClient) { $script:pwClient.Dispose() } } catch { }
            $script:pwClient = $client2
            $script:pwChecks = $checks
            $script:pwTasks = @()
            $script:pwStage = 2
            $script:pwStarted = Get-Date
        } catch {
            try { if ($client2) { $client2.Dispose() } } catch { }
            $script:pwClient = $null; $script:pwChecks = @(); $script:pwStage = 0
        }
        return
    }
    if ($script:pwStage -eq 2) {
        $elapsed = if ($script:pwStarted) { ((Get-Date) - $script:pwStarted).TotalSeconds } else { 99 }
        $done = $true
        foreach ($chk in @($script:pwChecks)) { if ($chk.Task -and -not $chk.Task.IsCompleted) { $done = $false; break } }
        if (-not $done -and $elapsed -lt 10) { return }
        $added = @()
        foreach ($chk in @($script:pwChecks)) {
            $ok = $false
            if ($chk.PSObject.Properties['Radicle'] -and $chk.Radicle) {
                try { $ok = [bool](Invoke-RadicleApi $chk.Radicle '' 10 -AllowMissing) } catch { $ok = $false }
            } else {
                if (-not $chk.Task -or -not $chk.Task.IsCompleted) { continue }
                $status = 0
                try {
                    $resp = $chk.Task.Result
                    $status = [int]$resp.StatusCode
                    $ok = ($status -eq 200)
                    try { $resp.Dispose() } catch { }
                } catch { }
            }
            if ($ok) {
                try { if (Add-PortWatchBuild $chk.Candidate) { $added += [string]$chk.Candidate.Name } } catch { }
            }
        }
        if ($script:pwTimer) { $script:pwTimer.Stop() }
        try { if ($script:pwClient) { $script:pwClient.CancelPendingRequests(); $script:pwClient.Dispose() } } catch { }
        $script:pwClient = $null; $script:pwChecks = @(); $script:pwTasks = @(); $script:pwStage = 0
        if ($added.Count -gt 0) {
            Save-Config
            try { Update-DefaultBuildList } catch { }
            try { Update-BuildFilterButtons } catch { }
            Add-LogT 'log.portwatchAdded' @($added -join ', ')
            Show-Notification (T 'app.title') ((T 'msg.portwatchAdded') -f $added.Count, ($added -join ', ')) 'info' 10
        }
    }
}

function Get-GitHubReleaseFallback($b, [string]$tag = '') {
    $repo = [string]$b.updateRepo
    if (-not $repo) { return $null }
    $hostName = [string]$b.releaseHost
    if (-not $hostName) { $hostName = [string]$b.repoHost }
    if ($hostName -and $hostName -notmatch '(?i)github\.com') { return $null }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        if (-not $tag) { $tag = Get-ModLatestTag $repo }
        if (-not $tag) { return $null }
        $url = "https://github.com/$repo/releases/expanded_assets/$tag"
        $html = (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 20).Content
        $assets = @()
        foreach ($m in [regex]::Matches($html, 'href="([^"]*?/releases/download/[^"]+)"')) {
            $full = $m.Groups[1].Value
            if ($full -notmatch '^https?://') { $full = 'https://github.com' + $full }
            $name = [IO.Path]::GetFileName($full)
            if ($name) { $assets += [pscustomobject]@{ name = $name; browser_download_url = $full; size = 0; digest = '' } }
        }
        if ($assets.Count -eq 0) { return $null }
        return [pscustomobject]@{
            tag_name = $tag
            prerelease = $false
            draft = $false
            published_at = (Get-Date).ToString('o')
            html_url = "https://github.com/$repo/releases/tag/$tag"
            assets = $assets
        }
    } catch { return $null }
}

function Get-LatestRelease($b) {
    $repo = [string]$b.updateRepo
    $rad = Get-BuildRadicleInfo $b
    if (-not $repo -and -not $rad) { return $null }
    $filter = [string]$b.assetFilter
    $rels = @()
    $apiErr = $null
    if ($repo) {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $rels = @(Invoke-ReleaseApi $b 'list' '' 50)
        } catch {
            $fb = Get-GitHubReleaseFallback $b
            if ($fb) { return $fb }
            $apiErr = $_
        }
    }
    if ($rels.Count -eq 0 -and $rad) {
        $radRels = @(Get-RadicleReleases $b)
        if ($radRels.Count -gt 0) { $rels = @($radRels) }
    }
    if ($rels.Count -eq 0 -and $apiErr) { throw $apiErr }
    $cands = @($rels | Where-Object {
        if (-not $_ -or $_.draft) { return $false }
        if ($_.radicle_source) { return $true }
        $isLinux = [string]$_.tag_name -match '(?i)linux|proton'
        if (-not $isLinux) {
            $zips = @($_.assets | Where-Object { $_.name -match '\.zip$' })
            if ($zips.Count -gt 0 -and @($zips | Where-Object { $_.name -notmatch '(?i)linux|proton' }).Count -eq 0) { $isLinux = $true }
        }
        if ($isLinux) { return $false }
        if ($filter) { return (@($_.assets | Where-Object { Test-ReleaseAssetName $_.name $b }).Count -gt 0) }
        return $true
    })
    if ($cands.Count -eq 0) { return $null }
    if ([string]$b.channel -eq 'pre') {
        $preOnly = @($cands | Where-Object { $_.prerelease })
        if ($preOnly.Count -gt 0) { $cands = $preOnly }
    } else {
        $stable = @($cands | Where-Object { -not $_.prerelease })
        if ($stable.Count -gt 0) { $cands = $stable }
    }
    return ($cands | Sort-Object { try { [datetime]$_.published_at } catch { [datetime]::MinValue } } -Descending | Select-Object -First 1)
}

function Get-ReleaseList($b) {
    $repo = [string]$b.updateRepo
    $rad = Get-BuildRadicleInfo $b
    if (-not $repo -and -not $rad) { return @() }
    $chanKey = if ([string]$b.channel -eq 'pre') { 'all' } else { 'stable' }
    $repoKey = if ($repo) { $repo } else { [string]$rad.Rid }
    $key = $repoKey + '|' + $chanKey + '|' + [string]$b.assetFilter
    $cached = $script:versionCache[$key]
    if ($cached -and ((Get-Date) - $cached.At).TotalMinutes -lt 10) { return @($cached.Items) }
    $rels = @()
    $apiErr = $null
    if ($repo) {
        try { $rels = @(Invoke-ReleaseApi $b 'list' '' 50) } catch { $apiErr = $_ }
    }
    if ($rels.Count -eq 0 -and $rad) {
        $radRels = @(Get-RadicleReleases $b)
        if ($radRels.Count -gt 0) { $rels = @($radRels) }
    }
    if ($rels.Count -eq 0 -and $apiErr) {
        # Cache negativa breve: evita di ripetere la chiamata per ogni combo.
        $script:versionCache[$key] = @{ At = (Get-Date).AddMinutes(-8); Items = @() }
        throw $apiErr
    }
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($rels)) {
        if (-not $r -or $r.draft) { continue }
        if ($chanKey -ne 'all' -and $r.prerelease) { continue }
        $tag = [string]$r.tag_name
        if (-not $tag) { continue }
        if ($tag -match '(?i)linux|proton') { continue }
        if (-not $r.radicle_source -and [string]$b.assetFilter) {
            $ok = $false
            foreach ($a in @($r.assets)) { if (Test-ReleaseAssetName ([string]$a.name) $b) { $ok = $true; break } }
            if (-not $ok) { continue }
        }
        $dt = Get-Date
        try { $dt = [datetime]$r.published_at } catch { }
        [void]$items.Add([pscustomobject]@{ Tag = $tag; Pre = [bool]$r.prerelease; Date = $dt })
    }
    $sorted = @($items | Sort-Object Date -Descending)
    $script:versionCache[$key] = @{ At = Get-Date; Items = $sorted }
    return $sorted
}

function Get-ReleaseByTag($b, [string]$tag) {
    $rad = Get-BuildRadicleInfo $b
    if (-not $tag -or (-not $b.updateRepo -and -not $rad)) { return $null }
    $apiErr = $null
    if ($b.updateRepo) {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $r = Invoke-ReleaseApi $b 'tag' $tag 50
            if ($r) { return $r }
        } catch {
            $fb = Get-GitHubReleaseFallback $b $tag
            if ($fb) { return $fb }
            $apiErr = $_
        }
    }
    if ($rad) {
        $want = ([string]$tag).Trim().TrimStart('v','V').ToLowerInvariant()
        foreach ($rr in @(Get-RadicleReleases $b)) {
            if (-not $rr) { continue }
            $rt = ([string]$rr.tag_name).Trim()
            if ($rt -ieq $tag -or (($rt -replace '^[vV]', '').ToLowerInvariant() -eq $want)) { return $rr }
        }
    }
    if ($apiErr) { throw $apiErr }
    return $null
}

function Get-TargetRelease($b) {
    $tag = [string]$b.version
    if ($tag) { return (Get-ReleaseByTag $b $tag) }
    return (Get-LatestRelease $b)
}

function Sync-VersionSelection($cmb, $b) {
    if (-not $cmb -or -not $b) { return }
    $old = $script:suppressComboEvents
    $script:suppressComboEvents = $true
    try {
        $cmb.IsEnabled = ([bool]$b.updateRepo -or [bool](Get-BuildRadicleInfo $b)) -and -not ($b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled)
        $want = [string]$b.version
        $idx = 0
        for ($i = 0; $i -lt $cmb.Items.Count; $i++) {
            $it = $cmb.Items[$i]
            $tag = ''
            if ($it -is [System.Windows.Controls.ComboBoxItem]) { $tag = [string]$it.Tag } else { $tag = [string]$it }
            if ($want -and $tag -eq $want) { $idx = $i; break }
        }
        if ($cmb.SelectedIndex -ne $idx) { $cmb.SelectedIndex = $idx }
    } finally { $script:suppressComboEvents = $old }
}

function Set-VersionComboPlaceholder($cmb, $b) {
    if (-not $cmb -or -not $b) { return }
    $old = $script:suppressComboEvents
    $script:suppressComboEvents = $true
    try {
        $cmb.Items.Clear()
        $auto = New-Object System.Windows.Controls.ComboBoxItem
        $auto.Content = (T 'build.versionAuto')
        $auto.Tag = ''
        [void]$cmb.Items.Add($auto)
        $want = [string]$b.version
        $sel = 0
        if ($want) {
            $ci = New-Object System.Windows.Controls.ComboBoxItem
            $ci.Content = $want
            $ci.Tag = $want
            [void]$cmb.Items.Add($ci)
            $sel = 1
        }
        $cmb.SelectedIndex = $sel
        $cmb.IsEnabled = ([bool]$b.updateRepo -or [bool](Get-BuildRadicleInfo $b)) -and -not ($b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled)
    } finally { $script:suppressComboEvents = $old }
}

function Fill-VersionCombo($cmb, $b) {
    if (-not $cmb -or -not $b) { return }
    $old = $script:suppressComboEvents
    $script:suppressComboEvents = $true
    $script:versionFilling = $true
    try {
        $cmb.Items.Clear()
        $auto = New-Object System.Windows.Controls.ComboBoxItem
        $auto.Content = (T 'build.versionAuto')
        $auto.Tag = ''
        [void]$cmb.Items.Add($auto)
        $sel = 0
        $items = @()
        $updatesOff = [bool]($b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled)
        if (([bool]$b.updateRepo -or [bool](Get-BuildRadicleInfo $b)) -and -not $updatesOff) {
            try { $items = @(Get-ReleaseList $b) } catch { $err = $_.Exception.Message; if ($err -match '403|rate limit') { $err = T 'msg.rateLimit' }; Add-LogT 'log.versionFail' @($err) }
        }
        $want = [string]$b.version
        foreach ($it in $items) {
            $ci = New-Object System.Windows.Controls.ComboBoxItem
            $ci.Content = if ($it.Pre) { $it.Tag + ' (pre)' } else { $it.Tag }
            $ci.Tag = $it.Tag
            [void]$cmb.Items.Add($ci)
            if ($want -and [string]$it.Tag -eq $want) { $sel = $cmb.Items.Count - 1 }
        }
        if ($want -and $sel -eq 0) {
            $ci = New-Object System.Windows.Controls.ComboBoxItem
            $ci.Content = $want
            $ci.Tag = $want
            [void]$cmb.Items.Add($ci)
            $sel = $cmb.Items.Count - 1
        }
        $cmb.SelectedIndex = $sel
        $cmb.IsEnabled = ([bool]$b.updateRepo -or [bool](Get-BuildRadicleInfo $b)) -and -not $updatesOff
    } finally {
        $script:versionFilling = $false
        $script:suppressComboEvents = $old
    }
}

function Set-SelectedVersion($cmb) {
    if ($script:suppressComboEvents -or $script:versionFilling) { return }
    $b = Get-Build
    if (-not $b) { return }
    $tag = ''
    if ($cmb -and $cmb.SelectedIndex -ge 0) {
        $it = $cmb.Items[$cmb.SelectedIndex]
        if ($it -is [System.Windows.Controls.ComboBoxItem]) { $tag = [string]$it.Tag }
    }
    if ($tag -eq [string]$b.version) { return }
    $b | Add-Member -NotePropertyName version -NotePropertyValue $tag -Force
    Save-Config
    $label = if ($tag) { $tag } else { T 'build.versionAuto' }
    Add-LogT 'log.version' @($b.name, $label)
    Update-Status
}

function Select-VendorAsset($b, $assets) {
    $zips = @($assets | Where-Object { $_.name -match '\.zip$' -and $_.name -notmatch '(?i)linux|proton' })
    if ($zips.Count -eq 0) { $zips = @($assets | Where-Object { $_.name -match '\.zip$' }) }
    if ($zips.Count -eq 0) { return $null }
    $vendor = [string]$b.gpuVendor
    if (-not $vendor) { $vendor = Get-DetectedGpuVendor }
    if ($vendor -eq 'amd') {
        $amd = @($zips | Where-Object { $_.name -match '(?i)amd' })
        if ($amd.Count -gt 0) { $zips = $amd }
        else { $nonNv = @($zips | Where-Object { $_.name -notmatch '(?i)nvidia' }); if ($nonNv.Count -gt 0) { $zips = $nonNv } }
    } elseif ($vendor -eq 'nvidia') {
        $nv = @($zips | Where-Object { $_.name -match '(?i)nvidia' -or $_.name -notmatch '(?i)amd|arc' })
        if ($nv.Count -gt 0) { $zips = $nv }
    }
    return ($zips | Sort-Object @{Expression={ if ($_.name -match 'FULL') { 0 } else { 1 } }}, @{Expression={ -$_.size }} | Select-Object -First 1)
}

function Get-RepoInfo($b) {
    $rad = Get-BuildRadicleInfo $b
    if ($rad) {
        try {
            $ri = Get-RadicleRepoInfo $rad
            if ($ri) {
                return [pscustomobject]@{ default_branch = $ri.Branch; full_name = $ri.Name; description = $ri.Description; radicle_rid = $ri.Rid }
            }
        } catch { }
        if (-not ([string]$b.updateRepo -match '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$')) { return $null }
    }
    $base = Get-ApiBase $b
    $forgeInfo = Get-BuildForgeInfo $b
    $repoName = if ($forgeInfo) { $forgeInfo.FullName } else { [string]$b.updateRepo }
    $headers = @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/json' }
    return (Invoke-RestMethod -Uri "$base/repos/$repoName" -Headers $headers -TimeoutSec 20)
}

function Get-RepoCommits($b, [string]$sha, [int]$max = 100, [string]$since = '') {
    $rad = Get-BuildRadicleInfo $b
    if ($rad) {
        try { return @(Get-RadicleCommits $rad $sha $max) } catch {
            if (-not ([string]$b.updateRepo -match '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$')) { throw }
        }
    }
    $base = Get-ApiBase $b
    $forgeInfo = Get-BuildForgeInfo $b
    $repoName = if ($forgeInfo) { $forgeInfo.FullName } else { [string]$b.updateRepo }
    $isGitHub = $base -like '*github.com*'
    $query = if ($isGitHub) { "?sha=$sha&per_page=$max" } else { "?sha=$sha&limit=$max" }
    if ($since) { $query += '&since=' + [uri]::EscapeDataString($since) }
    $headers = @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/json' }
    $resp = Invoke-RestMethod -Uri "$base/repos/$repoName/commits$query" -Headers $headers -TimeoutSec 20
    return @($resp | ForEach-Object { $_ })
}

function Get-CommitInfo($c) {
    if (-not $c) { return $null }
    $msg = [string]$c.commit.message
    return [pscustomobject]@{
        Sha = [string]$c.sha
        Date = [datetime]$c.commit.author.date
        Message = (($msg -split "`r?`n")[0])
    }
}

function Get-SourceBuildPlan($b) {
    if (-not $b) { return $null }
    foreach ($k in @('sourceRepo', 'sourceDir', 'sourceManifest', 'sourceBin', 'sourceOutput')) {
        if (-not $b.PSObject.Properties[$k] -or -not [string]$b.$k) { return $null }
    }
    $dir = Join-Path $root ([string]$b.sourceDir)
    $srcRepo = [string]$b.sourceRepo
    $radSrc = ConvertFrom-RadicleRepo $srcRepo
    if ($radSrc) {
        $radGit = Get-RadicleGitUrl $radSrc
        if ($radGit) { $srcRepo = $radGit }
    }
    return [pscustomobject]@{
        Repo = $srcRepo
        Branch = if ([string]$b.sourceBranch) { [string]$b.sourceBranch } else { 'main' }
        Dir = $dir
        Manifest = Join-Path $dir ([string]$b.sourceManifest)
        WorkDir = Split-Path -Parent (Join-Path $dir ([string]$b.sourceManifest))
        Bin = [string]$b.sourceBin
        Output = Join-Path $dir ([string]$b.sourceOutput)
        Locked = [bool]$b.sourceLocked
    }
}

function Get-CommitRepoPath($b) {
    $plan = Get-SourceBuildPlan $b
    if ($plan -and (Test-Path -LiteralPath (Join-Path $plan.Dir '.git'))) { return $plan.Dir }
    return (Get-RepoPath $b)
}

function Get-InstalledCommit($b) {
    $bi = Get-BuildInfoPath $b
    $commit = ''
    $baseCommit = ''
    $tag = ''
    if ($bi -and (Test-Path -LiteralPath $bi)) {
        foreach ($line in Get-Content -LiteralPath $bi -ErrorAction SilentlyContinue) {
            if ($line -match '^commit=([0-9a-fA-F]+)') { $commit = $Matches[1] }
            elseif ($line -match '^base_commit=([0-9a-fA-F]+)') { $baseCommit = $Matches[1] }
            elseif ($line -match '^tag=(.+)$') { $tag = $Matches[1].Trim() }
        }
    }
    if ($baseCommit) { return [pscustomobject]@{ Sha = $baseCommit; Ref = $baseCommit; Kind = 'base' } }
    if ($commit) { return [pscustomobject]@{ Sha = $commit; Ref = $commit; Kind = 'commit' } }
    if ($tag) {
        try {
            $c = @(Get-RepoCommits $b $tag 1)
            if ($c.Count -gt 0) { return [pscustomobject]@{ Sha = [string]$c[0].sha; Ref = $tag; Kind = 'tag' } }
        } catch { }
    }
    return $null
}

function Get-NewCommits($b) {
    $installed = Get-InstalledCommit $b
    $repo = Get-CommitRepoPath $b
    if ($git -and $installed -and (Test-Path -LiteralPath (Join-Path $repo '.git'))) {
        try {
            & $git -C $repo fetch --quiet origin 2>$null
            $branch = ''
            $def = "$(& $git -C $repo symbolic-ref --short refs/remotes/origin/HEAD 2>$null)".Trim()
            if ($def -like 'origin/*') { $branch = $def.Substring(7) } else { $branch = 'main' }
            $headSha = "$(& $git -C $repo rev-parse "origin/$branch" 2>$null)".Trim()
            if ($headSha) {
                $count = 0
                if ($installed.Sha) {
                    $cnt = "$(& $git -C $repo rev-list --count "$($installed.Sha)..origin/$branch" 2>$null)".Trim()
                    if ($cnt -match '^\d+$') { $count = [int]$cnt }
                }
                $head = [pscustomobject]@{ Sha = $headSha; Date = (Get-Date); Message = '' }
                return [pscustomobject]@{ Count = $count; Head = $head; Branch = $branch; Installed = $installed; Exact = $true }
            }
        } catch { }
    }
    $info = Get-RepoInfo $b
    $branch = if ($info.default_branch) { [string]$info.default_branch } else { 'main' }
    $headList = @(Get-RepoCommits $b $branch 1)
    if ($headList.Count -eq 0) { throw "nessun commit sul ramo $branch" }
    $head = Get-CommitInfo $headList[0]
    $installed = Get-InstalledCommit $b
    if (-not $installed) { throw 'commit installato non determinabile' }
    if ($head.Sha -eq $installed.Sha) {
        return [pscustomobject]@{ Count = 0; Head = $head; Branch = $branch; Installed = $installed; Exact = $true }
    }
    $since = ''
    try {
        $instList = @(Get-RepoCommits $b $installed.Ref 1)
        if ($instList.Count -gt 0) { $since = [string]$instList[0].commit.author.date }
    } catch { }
    if (-not $since -and $git) {
        $repo = Get-CommitRepoPath $b
        if (Test-Path -LiteralPath (Join-Path $repo '.git')) {
            $localDate = "$(& $git -C $repo show -s --format=%cI $installed.Ref 2>$null)".Trim()
            if ($localDate) { $since = $localDate }
        }
    }
    $list = if ($since) { @(Get-RepoCommits $b $branch 100 $since) } else { @(Get-RepoCommits $b $branch 100) }
    $idx = -1
    for ($i = 0; $i -lt $list.Count; $i++) {
        if ([string]$list[$i].sha -eq $installed.Sha) { $idx = $i; break }
    }
    $count = if ($idx -ge 0) { $idx } else { $list.Count }
    if ($count -le 0 -and $head.Sha -ne $installed.Sha) { $count = 1 }
    return [pscustomobject]@{ Count = $count; Head = $head; Branch = $branch; Installed = $installed; Exact = ($idx -ge 0) }
}

function Ensure-SourceCheckout($plan, [string]$sha) {
    if (-not $git) { throw (T 'msg.gitMissing') }
    if (-not (Test-Path -LiteralPath $plan.Dir)) {
        $parent = Split-Path -Parent $plan.Dir
        if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $plan.Dir '.git'))) {
        if (Test-Path -LiteralPath $plan.Dir) {
            $probe = @(Get-ChildItem -LiteralPath $plan.Dir -Force -ErrorAction SilentlyContinue)
            if ($probe.Count -gt 0) { throw ((T 'log.sourceDirBusy') -f $plan.Dir) }
            Remove-Item -LiteralPath $plan.Dir -Force -Recurse -ErrorAction SilentlyContinue
        }
        Add-LogT 'log.sourceCloning' @($plan.Repo)
        & $git clone --filter=blob:none --no-checkout $plan.Repo $plan.Dir 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $plan.Dir '.git'))) {
            Remove-Item -LiteralPath $plan.Dir -Recurse -Force -ErrorAction SilentlyContinue
            throw ((T 'log.sourceCloneFail') -f $plan.Repo)
        }
    }
    $hasSha = $false
    & $git -C $plan.Dir cat-file -e "$sha^{commit}" 2>$null
    if ($LASTEXITCODE -eq 0) { $hasSha = $true }
    if (-not $hasSha) {
        & $git -C $plan.Dir fetch --tags --prune origin 2>&1 | Out-Null
        & $git -C $plan.Dir cat-file -e "$sha^{commit}" 2>$null
        if ($LASTEXITCODE -eq 0) { $hasSha = $true }
    }
    if (-not $hasSha) {
        & $git -C $plan.Dir fetch --depth=1 origin $sha 2>&1 | Out-Null
        & $git -C $plan.Dir cat-file -e "$sha^{commit}" 2>$null
        if ($LASTEXITCODE -eq 0) { $hasSha = $true }
    }
    if (-not $hasSha) { throw ((T 'log.sourceCommitMissing') -f $sha) }
    & $git -C $plan.Dir checkout --force $sha 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw ((T 'log.sourceCheckoutFail') -f $sha) }
    Add-LogT 'log.sourceCheckout' @($plan.Dir, ($sha.Substring(0, [Math]::Min(8, $sha.Length))))
}

function Start-SourceCompile($b, $plan, [string]$sha) {
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        Show-Notification (T 'app.title') (T 'msg.closeGameFirst') 'warning' 8
        return $false
    }
    if ($script:buildProc -and -not $script:buildProc.HasExited) { Add-LogT 'log.compileRunning'; return $false }
    $tc = Test-CargoToolchain
    if (-not $tc.Ok) {
        if (-not (Install-Toolchain $tc.Why)) {
            Show-Notification (T 'app.title') ((T 'msg.customToolchainFail') + "`n`n" + $tc.Why) 'warning' 10
            return $false
        }
    }
    $homePath = Get-HomePath $b
    if (-not $homePath) { $homePath = $root }
    New-Item -ItemType Directory -Force -Path $homePath | Out-Null
    $logFile = Join-Path $homePath ('build-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
    $script:buildLog = $logFile
    $script:buildLogLines = 0
    $script:buildIdRunning = [string]$script:buildId
    $script:sourceBuildCtx = [pscustomobject]@{
        BuildId = [string]$script:buildId
        SourceDir = $plan.Dir
        Output = $plan.Output
        Sha = $sha
    }
    Add-LogT 'log.sourceBuildStart' @($b.name)
    Set-Bar 5; Pump
    $locked = if ($plan.Locked) { ' --locked' } else { '' }
    $cmd = "& '$cargo' build --release$locked --bin '$($plan.Bin)' --manifest-path '$($plan.Manifest)' *> '$logFile'; exit `$LASTEXITCODE"
    $script:buildProc = Start-HiddenPowerShell "-NoProfile -ExecutionPolicy Bypass -Command `"$cmd`"" $plan.WorkDir
    $script:buildTimer.Start()
    return $true
}

function Complete-SourceBuild($b, $ctx) {
    if (-not (Test-Path -LiteralPath $ctx.Output)) {
        Add-LogT 'log.sourceBuildNoExe' @($ctx.Output)
        Show-Notification (T 'app.title') ((T 'log.sourceBuildNoExe') -f $ctx.Output) 'error' 10
        return $false
    }
    $dest = Get-ExePath $b
    $destDir = Split-Path -Parent $dest
    if ($destDir) { New-Item -ItemType Directory -Force -Path $destDir | Out-Null }
    $installed = Get-ExePath $b
    if (Test-Path -LiteralPath $installed) {
        $bkDir = Join-Path $root 'backup'
        New-Item -ItemType Directory -Force -Path $bkDir | Out-Null
        $bkName = (($b.name -replace '[^\w.-]', '_') + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.exe')
        Copy-Item -LiteralPath $installed -Destination (Join-Path $bkDir $bkName) -Force -ErrorAction SilentlyContinue
    }
    $tmpDest = $dest + '.new'
    Copy-Item -LiteralPath $ctx.Output -Destination $tmpDest -Force
    Move-Item -LiteralPath $tmpDest -Destination $dest -Force
    if ($b.launchMode -eq 'cmd') {
        $rt = Get-RuntimePath $b
        if ($rt) {
            $bin = Join-Path $rt 'bin'
            if (Test-Path -LiteralPath $bin) {
                $rtExe = Join-Path $bin 'larp.exe'
                if ([IO.Path]::GetFullPath($rtExe) -ne [IO.Path]::GetFullPath($dest)) {
                    $tmpRt = $rtExe + '.new'
                    Copy-Item -LiteralPath $ctx.Output -Destination $tmpRt -Force
                    Move-Item -LiteralPath $tmpRt -Destination $rtExe -Force
                }
            }
        }
    }
    $head = $ctx.Sha
    if (-not $head -and $git) { $head = "$(& $git -C $ctx.SourceDir rev-parse HEAD 2>$null)".Trim() }
    $bi = Get-BuildInfoPath $b
    if ($bi) {
        $keep = @()
        if (Test-Path -LiteralPath $bi) { $keep = @(Get-Content -LiteralPath $bi -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch '^(version|commit|built|source_dir|exe_sha256)=' }) }
        @($keep + "version=dev" + "commit=$head" + "built=$((Get-Date).ToString('o'))" + "source_dir=$($ctx.SourceDir)") | Set-Content -LiteralPath $bi -Encoding ASCII
    }
    $sha = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
    Add-LogT 'log.sourceBuildDone' @($b.name, ($head.Substring(0, [Math]::Min(9, $head.Length))), $sha.Substring(0, 12))
    Show-Notification (T 'app.title') ((T 'msg.sourceBuildDone') -f $b.name) 'info' 10
    return $true
}

function Test-BuildSourceInstallable($b) {
    if (-not $b) { return $false }
    $plan = Get-SourceBuildPlan $b
    if ($plan) { return [bool]$git }
    if ([bool]$b.precompiled -and [string]$b.installer -ne 'source') { return $false }
    $repo = Get-RepoPath $b
    if (-not (Test-Path -LiteralPath (Join-Path $repo '.git'))) { return $false }
    if ([bool]$b.manifest -or [bool]$b.cargoPackage -or [string]$b.launchMode -eq 'script') { return $true }
    return $false
}

function Check-NewCommits {
    $b = Get-Build
    if ($b -and $b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled) {
        Add-LogT 'msg.updatesDisabled' @($b.name)
        if ($ui.TxtCommitStatus) { $ui.TxtCommitStatus.Text = ((T 'msg.updatesDisabled') -f $b.name) }
        return
    }
    if (-not $b -or -not $b.updateRepo) {
        Show-Notification (T 'app.title') (T 'msg.noCommitRepo') 'warning' 8
        return
    }
    $script:pendingCommits = $null
    if ($ui.TxtCommitStatus) { $ui.TxtCommitStatus.Text = (T 'msg.checkingCommits') }
    Add-LogT 'msg.checkingCommits'
    Set-Bar 20; Pump
    try {
        $info = Get-NewCommits $b
        $short = if ($info.Head.Sha.Length -ge 8) { $info.Head.Sha.Substring(0, 8) } else { $info.Head.Sha }
        if ($info.Count -le 0) {
            if ($ui.TxtCommitStatus) { $ui.TxtCommitStatus.Text = (T 'status.commitsNone') }
            Add-LogT 'log.commitsNone' @($b.name)
        } else {
            $countText = if ($info.Exact) { [string]$info.Count } else { "$($info.Count)+" }
            $installable = Test-BuildSourceInstallable $b
            if ($installable) {
                $script:pendingCommits = @{ BuildId = [string]$script:buildId; Count = $countText; Head = $info.Head.Sha; Branch = $info.Branch; Installable = $true }
            } else {
                $script:pendingCommits = $null
            }
            $status = ((T 'status.commitsFound') -f $countText, $info.Branch, $short)
            if (-not $installable) { $status += "`n" + (T 'status.commitsNotInstallable') }
            if ($ui.TxtCommitStatus) { $ui.TxtCommitStatus.Text = $status }
            Add-LogT 'log.commitsChecked' @($b.name, $countText, $info.Branch)
            Show-Notification (T 'app.title') ((T 'msg.newCommits') -f $b.name, $countText, $info.Branch, $short) 'info' 12
            if (-not $installable) { Show-Notification (T 'app.title') (T 'msg.commitsSourceOnly') 'warning' 12 }
        }
    } catch {
        $script:pendingCommits = $null
        $err = $_.Exception.Message
        if ($err -match '403|rate limit') { $err = T 'msg.rateLimit' }
        if ($ui.TxtCommitStatus) { $ui.TxtCommitStatus.Text = ((T 'status.commitsError') -f $err) }
        Add-LogT 'status.commitsError' @($err)
    } finally {
        Set-Bar 0
        Update-Status
    }
}

function Install-NewCommits {
    $b = Get-Build
    if ($b -and $b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled) {
        Add-LogT 'msg.updatesDisabled' @($b.name)
        Show-Notification (T 'app.title') ((T 'msg.updatesDisabled') -f $b.name) 'info' 8
        return
    }
    $p = $script:pendingCommits
    if (-not $b -or -not $p -or $p.BuildId -ne [string]$script:buildId) {
        Show-Notification (T 'app.title') (T 'msg.checkCommitsFirst') 'info' 8
        return
    }
    $ans = Show-Confirm (T 'app.title') (T 'confirm.installCommits')
    if ($ans -ne 'Yes') { return }
    if (-not (Test-BuildSourceInstallable $b)) {
        Show-Notification (T 'app.title') (T 'msg.commitsSourceOnly') 'warning' 12
        Add-LogT 'msg.commitsSourceOnly'
        return
    }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        Show-Notification (T 'app.title') ((T 'msg.closeForUpdate') -f $b.name) 'warning' 8
        return
    }
    if (-not $git) {
        Show-Notification (T 'app.title') (T 'msg.gitMissing') 'warning' 8
        return
    }
    if ($script:buildProc -and -not $script:buildProc.HasExited) {
        Add-LogT 'log.compileRunning'
        Show-Notification (T 'app.title') (T 'log.compileRunning') 'warning' 8
        return
    }
    $plan = Get-SourceBuildPlan $b
    if ($plan) {
        try {
            $short = $p.Head.Substring(0, [Math]::Min(8, $p.Head.Length))
            Add-LogT 'log.installingCommits' @($short, $b.name)
            Ensure-SourceCheckout $plan $p.Head
            $script:pendingCommits = $null
            if ($ui.TxtCommitStatus) { $ui.TxtCommitStatus.Text = (T 'status.commitsNone') }
            Add-LogT 'log.commitsInstalled' @($short, $b.name)
            $script:postCompileBuild = [string]$script:buildId
            $script:postCompilePrepare = ([string]$b.launchMode -eq 'script')
            if (-not (Start-SourceCompile $b $plan $p.Head)) {
                $script:postCompilePrepare = $false
                $script:postCompileBuild = ''
                $script:pendingCommits = $p
                if ($ui.TxtCommitStatus) { $ui.TxtCommitStatus.Text = ((T 'status.commitsFound') -f $p.Count, $p.Branch, $short) }
            }
        } catch {
            Add-LogT 'log.commitsInstallFail' @($_.Exception.Message)
            Show-Notification (T 'app.title') ((T 'log.commitsInstallFail') -f $_.Exception.Message) 'error' 10
        }
        return
    }
    $manifest = Get-ManifestPath $b
    if (-not $manifest -or -not (Test-Path -LiteralPath $manifest)) {
        Add-LogT 'log.manifestMissing'
        Show-Notification (T 'app.title') (T 'log.manifestMissing') 'warning' 8
        return
    }
    $repo = Get-RepoPath $b
    try {
        Add-LogT 'log.installingCommits' @(($p.Head.Substring(0, [Math]::Min(8, $p.Head.Length))), $b.name)
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $bkDir = Join-Path $root 'backup'
        New-Item -ItemType Directory -Force -Path $bkDir | Out-Null
        $patch = Join-Path $bkDir ("commits-$stamp.patch")
        & $git -C $repo diff HEAD --output="$patch" 2>$null
        $branchName = "backup-commit-$stamp"
        & $git -C $repo branch $branchName HEAD 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { Add-LogT 'log.commitBackup' @($branchName, $patch) }
        else { Add-LogT 'log.commitBackupFail' @($branchName) }
        $untracked = @(& $git -C $repo ls-files --others --exclude-standard 2>$null)
        if ($untracked.Count -gt 0) { Add-LogT 'log.commitBackupUntracked' @($untracked.Count) }
        & $git -C $repo fetch --tags --prune origin 2>&1 | Out-Null
        & $git -C $repo checkout --force $p.Head 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "checkout $($p.Head) non riuscito" }
        $script:pendingCommits = $null
        if ($ui.TxtCommitStatus) { $ui.TxtCommitStatus.Text = (T 'status.commitsNone') }
        Add-LogT 'log.commitsInstalled' @(($p.Head.Substring(0, [Math]::Min(8, $p.Head.Length))), $b.name)
        $script:postCompileBuild = [string]$script:buildId
        $script:postCompilePrepare = $true
        Compile-Selected
    } catch {
        Add-LogT 'log.commitsInstallFail' @($_.Exception.Message)
        Show-Notification (T 'app.title') ((T 'log.commitsInstallFail') -f $_.Exception.Message) 'error' 10
    }
}

function Check-BuildUpdate($b, [switch]$Fetch, [switch]$Prompt) {
    if ($b -and $b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled) {
        Add-LogT 'msg.updatesDisabled' @($b.name)
        if ($ui.TxtCommitStatus) { $ui.TxtCommitStatus.Text = ((T 'msg.updatesDisabled') -f $b.name) }
        return
    }
    Add-LogT 'msg.checking'; Set-Bar 25; Pump
    try {        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rel = Get-LatestRelease $b
        if (-not $rel) { Add-LogT 'log.noRelease'; Set-Bar 0; return }
        $tag = [string]$rel.tag_name
        $url = [string]$rel.html_url
        $pre = if ($rel.prerelease) { ' (pre-release)' } else { '' }
        Add-LogT 'log.latestRelease' @($pre, $tag)
        if ($Prompt -and $tag -and $url -and -not ($b.precompiled -and $script:buildId -eq 'larp')) {
            $ans = Show-Confirm (T 'app.title') ((T 'confirm.openRelease') -f $tag, $b.name)
            if ($ans -eq 'Yes') { Start-Process $url }
        }
    } catch { $err = $_.Exception.Message; if ($err -match '403|rate limit') { $err = T 'msg.rateLimit' }; Add-LogT 'log.releaseCheck' @($err) }
    if ($Fetch -and -not $b.precompiled) {
        if ($git) {
            try {
                if ([string]$b.channel -eq 'pre' -and $tag) {
                    & $git -C (Get-RepoPath $b) fetch --tags --quiet origin 2>$null
                    $headSha = "$(& $git -C (Get-RepoPath $b) rev-parse HEAD 2>$null)".Trim()
                    $tagSha = "$(& $git -C (Get-RepoPath $b) rev-parse "$tag^{commit}" 2>$null)".Trim()
                    if ($headSha -and $tagSha -and $headSha -ne $tagSha) { Add-LogT 'log.upstreamRelease' @($tag) }
                    elseif ($tagSha) { Add-LogT 'log.upstreamAtTag' @($tag) }
                    else { Add-LogT 'log.upstreamTagMissing' @($tag) }
                } else {
                    & $git -C (Get-RepoPath $b) fetch --quiet origin 2>$null
                    $behind = "$(& $git -C (Get-RepoPath $b) rev-list --count 'HEAD..origin/main' 2>$null)".Trim()
                    if ($behind -and [int]$behind -gt 0) { Add-LogT 'log.upstreamCommits' @($behind) } else { Add-LogT 'log.upstreamNoCommits' }
                }
            } catch { Add-LogT 'log.upstreamFetchFail' }
        } else { Add-LogT 'log.upstreamNoGit' }
    }
    $st = Get-BuildState $b
    if ($b.precompiled) {
        $installed = Get-BuildInfoTag $b
        if (-not $installed) { $installed = Get-BuildVersion $b }
        if ($tag) {
            $it = ([string]$installed).ToLowerInvariant()
            $rt = ([string]$tag).ToLowerInvariant()
            $updated = $false
            if ($it -and $rt) {
                if ($it -eq $rt) { $updated = $true }
                else {
                    $iv = ($it -replace '[^0-9.]', '')
                    $rv = ($rt -replace '[^0-9.]', '')
                    if ($iv -and $rv -and ($iv -eq $rv -or $iv.StartsWith($rv) -or $rv.StartsWith($iv))) { $updated = $true }
                }
            }
            if ($updated) { Add-LogT 'msg.precompiledUpdated' @($installed, $tag) }
            else {
                Add-LogT 'msg.precompiledNew' @($installed, $tag)
                if ($Prompt -and $b.precompiled -and $script:buildId -eq 'larp') {
                    $ans = Show-Confirm (T 'app.title') ((T 'confirm.larpUpdate') -f $tag, $installed)
                    if ($ans -eq 'Yes') { Install-LarpRuntime }
                }
            }
        } else { Add-LogT 'msg.precompiled' }
    } else {
        if ($st.Need) { Add-LogT 'log.buildNeed' @($st.Why) } else { Add-LogT 'msg.buildOK' }
    }
    Set-Bar 0; Pump
}

function Get-CustomEngine($b) {
    if (-not $b) { return 'generic' }
    $repo = Get-RepoPath $b
    if (-not $repo) { return 'generic' }
    $exeName = ''
    try { $exeName = [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) } catch { }
    $proc = [string]$b.process
    if (Test-ClancyBuild $b -or $exeName -ieq 'clancy' -or $proc -ieq 'clancy') { return 'clancy' }
    try {
        if (Test-Path -LiteralPath (Join-Path $repo 'bin\clancy.exe')) { return 'clancy' }
    } catch { }
    # VODKA family (VODKA, VODKA RDNA, Vodka Continued): LARP-derived runtime launched with "run <game> --execute --console".
    if ($exeName -match '(?i)^vodka($|[-_.])' -or $proc -match '(?i)^vodka($|[-_.])') { return 'vodka' }

    # Marker files written by the known runtimes or shipped with their sources.
    $markers = @{
        'darner'  = @('.darner-root', 'darner.example.toml', 'darner.toml')
        'larp'    = @('.larp-root', 'larp.example.toml', 'larp.toml')
        'victory' = @('.victory-root', 'victory.example.toml')
        'kestrel' = @('.kestrel-root', 'kestrel.example.toml', 'apps\kestrel-next', 'crates\kn-core', 'scripts\start-kestrel-next.ps1', 'scripts\start-kestrel-next.cmd')
    }
    foreach ($engine in @('darner', 'larp', 'victory', 'kestrel')) {
        foreach ($marker in $markers[$engine]) {
            if (Test-Path -LiteralPath (Join-Path $repo $marker)) { return $engine }
        }
    }
    foreach ($name in @('Play-Darner.cmd', 'play-darner.cmd', 'Play-Victory.cmd', 'Play-Larp.cmd', 'start-kestrel-next.cmd')) {
        if (Test-Path -LiteralPath (Join-Path $repo $name)) {
            if ($name -match '(?i)darner') { return 'darner' }
            if ($name -match '(?i)victory') { return 'victory' }
            if ($name -match '(?i)larp') { return 'larp' }
            if ($name -match '(?i)kestrel') { return 'kestrel' }
        }
    }

    # Configured exe/process names: darner.exe, victory-bogdy.exe, kestrel-next.exe...
    foreach ($engine in @('darner', 'larp', 'victory', 'kestrel')) {
        if ($exeName -like ($engine + '*') -or $proc -like ($engine + '*')) { return $engine }
    }

    # Source trees: package name, workspace members, crates/apps folders.
    $cargo = Join-Path $repo 'Cargo.toml'
    if (Test-Path -LiteralPath $cargo) {
        $txt = ''
        try { $txt = Get-Content -LiteralPath $cargo -Raw -ErrorAction SilentlyContinue } catch { }
        if ($txt) {
            if ($txt -match '(?im)^\s*name\s*=\s*"kestrel-next"' -or
                $txt -match '(?im)members\s*=\s*\[[^\]]*(kestrel-next|kn-)' -or
                $txt -match '(?im)[\\/"]kestrel-next[-_/]') { return 'kestrel' }
            foreach ($engine in @('darner', 'larp', 'victory')) {
                if ($txt -match ('(?im)^\s*name\s*=\s*"[^"\r\n]*' + $engine) -or
                    $txt -match ('(?im)members\s*=\s*\[[^\]]*' + $engine) -or
                    $txt -match ('(?im)[\\/"]' + $engine + '[-_/]') -or
                    $txt -match ('(?im)[-_]' + $engine + '\b')) { return $engine }
            }
        }
    }
    foreach ($sub in @('crates', 'apps', 'src', 'bin')) {
        $dir = Join-Path $repo $sub
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($engine in @('darner', 'larp', 'victory')) {
            if (Test-Path -LiteralPath (Join-Path $dir $engine)) { return $engine }
            $hit = @(Get-ChildItem -LiteralPath $dir -Directory -Filter ($engine + '*') -ErrorAction SilentlyContinue | Select-Object -First 1)
            if ($hit.Count -gt 0) { return $engine }
        }
    }
    return 'generic'
}

function Sync-GenericRuntimeLibs($b) {
    $repo = Get-RepoPath $b
    $exeDir = Split-Path -Parent (Get-ExePath $b)
    if (-not $repo -or -not $exeDir -or -not (Test-Path -LiteralPath $repo) -or -not (Test-Path -LiteralPath $exeDir)) { return }
    $map = @{
        'D3D12' = 'D3D12Core.dll'
        'dlss' = 'nvngx_dlss.dll'
        'fsr' = 'amd_fidelityfx_loader_dx12.dll'
        'xess' = 'libxess.dll'
        'streamline' = 'sl.interposer.dll'
    }
    foreach ($name in $map.Keys) {
        $target = Join-Path $exeDir $name
        if (Test-Path -LiteralPath $target) { continue }
        $marker = $map[$name]
        $src = @(Get-ChildItem -LiteralPath $repo -Recurse -File -Filter $marker -ErrorAction SilentlyContinue |
            Where-Object { $_.Directory.Name -ieq $name -and $_.FullName -notmatch '\\target\\' } |
            Select-Object -First 1)
        if ($src.Count -gt 0) {
            Copy-Item -LiteralPath $src[0].Directory.FullName -Destination $target -Recurse -Force -ErrorAction SilentlyContinue
            Add-LogT 'log.libsCopied' @(1, $exeDir)
        }
    }
}

function Find-CustomLaunchScript($b) {
    $repo = Get-RepoPath $b
    if (-not $repo -or -not (Test-Path -LiteralPath $repo)) { return '' }
    $patterns = @('Play*.cmd', 'PLAY*.cmd', 'play*.cmd', 'Play*.bat', 'start*.cmd', 'start*.bat', 'run*.cmd', 'run*.bat', 'launch*.cmd', 'launch*.bat')
    foreach ($pat in $patterns) {
        $cand = @(Get-ChildItem -LiteralPath $repo -File -Filter $pat -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notmatch '(?i)^Get-|unins|install|setup|update|server|dedicated|build' } |
            Sort-Object Length -Descending | Select-Object -First 1)
        if ($cand.Count -gt 0) { return $cand[0].FullName.Substring($repo.Length).TrimStart('\') }
    }
    foreach ($rel in @('play.ps1', 'launch.ps1', 'start.ps1', 'run.ps1')) {
        if (Test-Path -LiteralPath (Join-Path $repo $rel)) { return $rel }
    }
    return ''
}

function Get-CustomDocInfo($b) {
    $info = [pscustomobject]@{
        Text = ''
        LaunchArgs = ''
        LaunchScript = ''
        EnvPrefix = ''
        NeedsDxc = $false
        NeedsDotNet8 = $false
        NeedsPageFile = $false
    }
    $repo = Get-RepoPath $b
    if (-not $repo -or -not (Test-Path -LiteralPath $repo)) { return $info }
    $readme = @(Get-ChildItem -LiteralPath $repo -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '(?i)^readme(\.|$)' } |
        Sort-Object @{Expression={ if ($_.Name -match '(?i)\.md$') { 0 } else { 1 } }}, @{Expression={ -$_.Length }} |
        Select-Object -First 1)
    if ($readme.Count -eq 0) { return $info }
    $txt = ''
    try { $txt = Get-Content -LiteralPath $readme[0].FullName -Raw -ErrorAction SilentlyContinue } catch { }
    if (-not $txt) { return $info }
    if ($txt.Length -gt 262144) { $txt = $txt.Substring(0, 262144) }
    $info.Text = $txt

    foreach ($prefix in @('KN_', 'DARNER_', 'VICTORY_', 'LARP_', 'KESTREL_', 'CLANCY_')) {
        if ($txt -match ('(?m)\b' + [regex]::Escape($prefix) + '[A-Z0-9_]+')) { $info.EnvPrefix = $prefix; break }
    }
    if ($txt -match '(?im)\brun\b[^\r\n`]{0,200}--execute') {
        $info.LaunchArgs = 'run "{game}" --execute'
    } elseif ($txt -match '(?im)\brun\b[^\r\n`]{0,200}(game_scarlett_master|\.exe)') {
        $info.LaunchArgs = 'run "{game}" --execute'
    }

    foreach ($m in [regex]::Matches($txt, '(?i)(?<![A-Za-z0-9._-])((?:scripts[\\/])?[A-Za-z0-9._-]*(?:start|play|launch)[A-Za-z0-9._-]*\.(?:cmd|bat|ps1))')) {
        $rel = ($m.Groups[1].Value -replace '/', '\')
        foreach ($cand in @($rel, (Join-Path 'scripts' $rel))) {
            if (Test-Path -LiteralPath (Join-Path $repo $cand)) { $info.LaunchScript = $cand; break }
        }
        if ($info.LaunchScript) { break }
    }
    if (-not $info.LaunchScript) {
        foreach ($pat in @('scripts\start*.ps1', 'scripts\start*.cmd', 'scripts\start*.bat', 'scripts\play*.ps1', 'scripts\play*.cmd', 'start*.cmd', 'start*.bat', 'start*.ps1', 'Play*.cmd', 'play*.cmd')) {
            $hit = @(Get-ChildItem -LiteralPath $repo -File -Filter $pat -ErrorAction SilentlyContinue | Select-Object -First 1)
            if ($hit.Count -gt 0) { $info.LaunchScript = $hit[0].FullName.Substring($repo.Length).TrimStart('\'); break }
        }
    }

    if ($txt -match '(?i)(windows sdk|\bdxc\.exe\b|\bdxc\b)') { $info.NeedsDxc = $true }
    if ($txt -match '(?i)\.net\s*8|dotnet[^\r\n]{0,20}8') { $info.NeedsDotNet8 = $true }
    if ($txt -match '(?i)page ?file') { $info.NeedsPageFile = $true }
    return $info
}

function Test-DxcAvailable {
    if ($env:DXC) {
        if (Test-Path -LiteralPath $env:DXC) { return $true }
        if (Get-Command $env:DXC -ErrorAction SilentlyContinue) { return $true }
    }
    if (Get-Command 'dxc.exe' -ErrorAction SilentlyContinue) { return $true }
    foreach ($base in @(${env:ProgramFiles(x86)}, $env:ProgramFiles)) {
        if (-not $base) { continue }
        $kits = Join-Path $base 'Windows Kits\10\bin'
        if (-not (Test-Path -LiteralPath $kits)) { continue }
        $hit = @(Get-ChildItem -LiteralPath $kits -Directory -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending |
            ForEach-Object { Join-Path $_.FullName 'x64\dxc.exe' } |
            Where-Object { Test-Path -LiteralPath $_ } |
            Select-Object -First 1)
        if ($hit.Count -gt 0) { return $true }
    }
    return $false
}

function Test-DotNet8Desktop {
    $dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
    if (-not $dotnet) { return $false }
    try {
        $out = & $dotnet.Source --list-runtimes 2>$null
        return [bool]($out -match 'Microsoft\.WindowsDesktop\.App\s+8\.')
    } catch { return $false }
}

function Get-CustomDocMissing($b) {
    $missing = @()
    if (-not $b -or -not $b.custom) { return $missing }
    $doc = Get-CustomDocInfo $b
    if (-not $doc.Text) { return $missing }
    if (-not $b.precompiled -and $doc.NeedsDxc -and -not (Test-DxcAvailable)) {
        $missing += 'Windows SDK / dxc.exe'
    }
    if ($doc.NeedsDotNet8 -and -not (Test-DotNet8Desktop)) {
        $missing += '.NET 8 Desktop Runtime'
    }
    if ($doc.NeedsPageFile) {
        try {
            $ramGb = [math]::Round((Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue).TotalPhysicalMemory / 1GB)
            $pfMb = 0
            $pf = @(Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue)
            foreach ($p in $pf) { $pfMb += [int]$p.AllocatedBaseSize }
            if ($ramGb -gt 0 -and $ramGb -lt 32 -and $pfMb -lt 16384) {
                $missing += 'pagefile (>= 16 GB)'
            }
        } catch { }
    }
    return $missing
}

function Report-CustomDocMissing($b) {
    if (-not $b -or -not $b.custom) { return }
    if (-not $script:docReported) { $script:docReported = @{} }
    $key = [string]$b.name
    if ($script:docReported.ContainsKey($key)) { return }
    try {
        $missing = @(Get-CustomDocMissing $b)
        if ($missing.Count -gt 0) {
            $script:docReported[$key] = $true
            Add-LogT 'log.docMissing' @($b.name, ($missing -join ', '))
        }
    } catch { }
}

function Sync-KestrelRuntimeLibs($b) {
    $exeDir = Split-Path -Parent (Get-ExePath $b)
    if (-not $exeDir -or -not (Test-Path -LiteralPath $exeDir)) { return }
    $donors = @()
    foreach ($id in @('bogdy', 'vodka', 'vodkardna', 'larpcity', 'larp')) {
        try {
            $h = Get-HomePath $script:cfg.builds.$id
            if ($h -and (Test-Path -LiteralPath $h)) { $donors += $h }
        } catch { }
    }
    foreach ($name in @('D3D12', 'dlss', 'fsr', 'xess')) {
        $target = Join-Path $exeDir $name
        if (Test-Path -LiteralPath $target) { continue }
        foreach ($donor in $donors) {
            $src = Join-Path $donor $name
            if (Test-Path -LiteralPath $src) {
                Copy-Item -LiteralPath $src -Destination $target -Recurse -Force -ErrorAction SilentlyContinue
                Add-LogT 'log.libsCopied' @(1, $exeDir)
                break
            }
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $exeDir 'D3D12\D3D12Core.dll'))) {
        $candidates = @()
        if (${env:ProgramFiles(x86)}) {
            $candidates += (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\Redist\D3D\x64\D3D12Core.dll')
        }
        if ($env:USERPROFILE) {
            $nuget = Join-Path $env:USERPROFILE '.nuget\packages\microsoft.direct3d.d3d12'
            if (Test-Path -LiteralPath $nuget) {
                try {
                    $hit = @(Get-ChildItem -LiteralPath $nuget -Recurse -Depth 6 -Filter 'D3D12Core.dll' -File -ErrorAction SilentlyContinue |
                        Where-Object { $_.FullName -match '(?i)\\x64\\D3D12Core\.dll$' } |
                        Sort-Object LastWriteTime -Descending |
                        Select-Object -First 1)
                    if ($hit.Count -gt 0) { $candidates += $hit[0].FullName }
                } catch { }
            }
        }
        foreach ($src in $candidates) {
            if (-not (Test-Path -LiteralPath $src)) { continue }
            $target = Join-Path $exeDir 'D3D12'
            New-Item -ItemType Directory -Force -Path $target | Out-Null
            Copy-Item -LiteralPath $src -Destination (Join-Path $target 'D3D12Core.dll') -Force -ErrorAction SilentlyContinue
            Add-LogT 'log.libsCopied' @(1, $exeDir)
            break
        }
    }
}

function Get-KestrelMissingRuntime($b) {
    $missing = @()
    $exeDir = Split-Path -Parent (Get-ExePath $b)
    if (-not $exeDir -or -not (Test-Path -LiteralPath $exeDir)) { return $missing }
    if (-not (Test-Path -LiteralPath (Join-Path $exeDir 'D3D12\D3D12Core.dll'))) {
        $missing += 'D3D12\D3D12Core.dll'
    }
    return $missing
}

function Initialize-CustomBuild($b) {
    if (-not $b -or -not $b.custom) { return }
    foreach ($p in @('engine', 'exe', 'process', 'launchMode', 'launchArgs', 'launchScript', 'console', 'saveFamily')) {
        if (-not $b.PSObject.Properties[$p]) {
            $b | Add-Member -NotePropertyName $p -NotePropertyValue '' -Force
        }
    }
    $before = @{
        engine = [string]$b.engine
        exe = [string]$b.exe
        process = [string]$b.process
        launchMode = [string]$b.launchMode
        launchArgs = [string]$b.launchArgs
        launchScript = [string]$b.launchScript
        console = [string]$b.console
        saveFamily = [string]$b.saveFamily
    }
    $null = Resolve-CustomExe $b
    $engine = Get-CustomEngine $b
    $doc = $null
    if ($engine -eq 'generic') {
        $doc = Get-CustomDocInfo $b
        if ($doc.EnvPrefix) {
            if ($doc.EnvPrefix -eq 'KN_') { $engine = 'kestrel' }
            elseif ($doc.EnvPrefix -eq 'DARNER_') { $engine = 'darner' }
            elseif ($doc.EnvPrefix -eq 'VICTORY_') { $engine = 'victory' }
            elseif ($doc.EnvPrefix -eq 'LARP_') { $engine = 'larp' }
            elseif ($doc.EnvPrefix -eq 'CLANCY_') { $engine = 'clancy' }
        }
    }
    if ([string]$b.engine -ne $engine) {
        $b | Add-Member -NotePropertyName engine -NotePropertyValue $engine -Force
    }
    $exeBase = ''
    try { $exeBase = [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) } catch { }
    $exePath = Get-ExePath $b
    $hasExe = ($exeBase -and (Test-Path -LiteralPath $exePath))
    $rootScript = ''
    if ([string]$b.launchMode -eq 'script' -and [string]$b.launchScript) {
        $cand = Join-Path $root ([string]$b.launchScript)
        if (Test-Path -LiteralPath $cand) { $rootScript = [string]$b.launchScript }
    }

    if ($engine -eq 'clancy') {
        $b.saveFamily = 'larp'
        if (-not [string]$b.console) { $b.console = 'series-s' }
        $clancyBin = Join-Path (Get-RepoPath $b) 'bin\clancy.exe'
        if (Test-Path -LiteralPath $clancyBin) {
            $b.exe = 'bin\clancy.exe'
            $exeBase = 'clancy'
            $exePath = $clancyBin
            $hasExe = $true
        }
        $b.process = 'clancy'
        $b.launchMode = 'exe'
        $b.launchScript = ''
        $b.launchArgs = 'run "{game}" --execute --console series-s'
    } elseif ($engine -eq 'vodka') {
        $b.saveFamily = 'larp'
        if (-not [string]$b.console) { $b.console = 'series-s' }
        if ($exeBase) { $b.process = $exeBase }
        if (-not $rootScript) {
            $b.launchMode = 'exe'
            $b.launchScript = ''
            $b.launchArgs = 'run "{game}" --execute --console series-s'
        }
    } elseif ($engine -in @('darner', 'larp', 'victory', 'kestrel')) {
        if ($engine -eq 'larp' -or $engine -eq 'kestrel') { $b.saveFamily = 'larp' } else { $b.saveFamily = 'victory' }
        if (-not [string]$b.console) { $b.console = 'series-s' }
        if ($exeBase) { $b.process = $exeBase }
        if (-not $rootScript) {
            $b.launchMode = 'exe'
            $b.launchScript = ''
            if ($engine -eq 'larp') { $b.launchArgs = 'run "{game}" --execute --console series-s' }
            else { $b.launchArgs = 'run "{game}" --execute' }
        }
    } else {
        if (-not $doc) { $doc = Get-CustomDocInfo $b }
        if ($hasExe) {
            if ([string]$b.launchMode -notin @('script', 'external')) { $b.launchMode = 'exe' }
            if ([string]$b.process -ne $exeBase) { $b.process = $exeBase }
            if (-not [string]$b.launchArgs -and $doc -and $doc.LaunchArgs) { $b.launchArgs = $doc.LaunchArgs }
        } else {
            $scriptRel = Find-CustomLaunchScript $b
            if (-not $scriptRel -and $doc) { $scriptRel = [string]$doc.LaunchScript }
            if ($scriptRel) {
                $b.launchMode = 'external'
                $b.launchScript = $scriptRel
                $b.launchArgs = ''
            } elseif (-not [string]$b.launchMode) {
                $b.launchMode = 'exe'
            }
        }
        if ([string]$b.process -and $exeBase -and [string]$b.process -ne $exeBase -and [string]$b.launchMode -eq 'exe') {
            $b.process = $exeBase
        }
    }

    $homePath = Get-HomePath $b
    if ($homePath) { New-Item -ItemType Directory -Force -Path $homePath, (Join-Path $homePath 'cache'), (Join-Path $homePath 'data') | Out-Null }
    if ($hasExe) {
        try {
            if ($engine -eq 'larp') { Sync-LarpRuntimeLibs $b }
            elseif ($engine -eq 'darner' -or $engine -eq 'victory') { Sync-VictoryRuntimeLibs $b }
            elseif ($engine -eq 'kestrel') { Sync-KestrelRuntimeLibs $b }
            elseif ($engine -eq 'clancy') { }
            else { Sync-GenericRuntimeLibs $b }
        } catch { Add-LogT 'log.larpLibsFail' @($_.Exception.Message) }
    }
    if ($engine -eq 'kestrel') {
        $knMissing = @(Get-KestrelMissingRuntime $b)
        if ($knMissing.Count -gt 0) {
            if (-not $script:kestrelWarned) { $script:kestrelWarned = @{} }
            $knKey = [string]$b.name
            if (-not $script:kestrelWarned.ContainsKey($knKey)) {
                $script:kestrelWarned[$knKey] = $true
                Add-LogT 'log.kestrelRuntime' @(($knMissing -join ', '))
            }
        }
    }

    $after = @{
        engine = [string]$b.engine
        exe = [string]$b.exe
        process = [string]$b.process
        launchMode = [string]$b.launchMode
        launchArgs = [string]$b.launchArgs
        launchScript = [string]$b.launchScript
        console = [string]$b.console
        saveFamily = [string]$b.saveFamily
    }
    $changed = $false
    foreach ($k in $after.Keys) {
        if ($before[$k] -ne $after[$k]) { $changed = $true; break }
    }
    if ($changed) { Save-Config }
    if ($before.engine -ne $after.engine) { Add-LogT 'log.customProfile' @($b.name, $engine) }
    try { Report-CustomDocMissing $b } catch { }
}

function Resolve-CustomExe($b) {
    if (-not $b -or -not $b.custom) { return $false }
    foreach ($p in @('exe', 'process', 'launchMode', 'launchArgs')) {
        if (-not $b.PSObject.Properties[$p]) {
            $b | Add-Member -NotePropertyName $p -NotePropertyValue '' -Force
        }
    }
    $repo = Get-RepoPath $b
    if (-not $repo -or -not (Test-Path -LiteralPath $repo)) { return $false }
    $curName = ''
    try { $curName = [IO.Path]::GetFileName([string]$b.exe) } catch { }
    $curIsHelper = $curName -match '(?i)^(xtask|build|setup|unins|update|install|crash|report|helper)'
    $engine = Get-CustomEngine $b
    $curBase = ''
    try { $curBase = [IO.Path]::GetFileNameWithoutExtension($curName) } catch { }
    $engineMatches = ($engine -eq 'generic') -or (-not $curBase) -or ($curBase -like ($engine + '*'))
    if ($curName -and -not $curIsHelper -and $engineMatches -and (Test-Path -LiteralPath (Get-ExePath $b))) { return $false }

    $preferred = New-Object System.Collections.Generic.List[string]
    foreach ($e in @($engine, [string]$b.process)) {
        if ($e -and $e -ne 'generic') { $preferred.Add($e) }
    }
    if ($curName -and -not $curIsHelper) { $preferred.Add([IO.Path]::GetFileNameWithoutExtension($curName)) }

    $dirs = New-Object System.Collections.Generic.List[string]
    $dirs.Add((Join-Path $repo 'target\release'))
    $dirs.Add((Join-Path $repo 'target\x86_64-pc-windows-msvc\release'))
    $dirs.Add((Join-Path $repo 'bin'))
    $dirs.Add($repo)
    $targetRoot = Join-Path $repo 'target'
    if (Test-Path -LiteralPath $targetRoot) {
        foreach ($d in @(Get-ChildItem -LiteralPath $targetRoot -Directory -ErrorAction SilentlyContinue)) {
            if ($d.Name -match '(?i)release$') { $dirs.Add($d.FullName) }
            elseif ($d.Name -match '(?i)^(x86_64|aarch64|i686)') {
                $rel = Join-Path $d.FullName 'release'
                if (Test-Path -LiteralPath $rel) { $dirs.Add($rel) }
            }
        }
    }

    $candidates = @()
    foreach ($d in @($dirs | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        $candidates += @(Get-ChildItem -LiteralPath $d -File -Filter '*.exe' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notmatch '(?i)^(xtask|build|setup|unins|update|install|crash|report|helper)' })
    }
    if ($candidates.Count -eq 0) { return $false }

    $pick = $null
    foreach ($name in $preferred) {
        $pick = $candidates | Where-Object { [IO.Path]::GetFileNameWithoutExtension($_.Name) -ieq $name } |
            Sort-Object @{Expression={ -$_.Length }} | Select-Object -First 1
        if (-not $pick) {
            $pick = $candidates | Where-Object { [IO.Path]::GetFileNameWithoutExtension($_.Name) -like ($name + '*') } |
                Sort-Object @{Expression={ -$_.Length }} | Select-Object -First 1
        }
        if ($pick) { break }
    }
    if (-not $pick) {
        if ($curName -and -not $curIsHelper -and (Test-Path -LiteralPath (Get-ExePath $b))) { return $false }
        $pick = $candidates | Sort-Object @{Expression={ -$_.Length }} | Select-Object -First 1
    }
    if (-not $pick) { return $false }

    $rel = $pick.FullName.Substring($repo.Length).TrimStart('\')
    if ([string]$b.exe -eq $rel) { return $false }
    $b.exe = $rel
    $b.process = [IO.Path]::GetFileNameWithoutExtension($pick.Name)
    if ([string]$b.launchMode -notin @('script', 'external')) { $b.launchMode = 'exe' }
    if (-not [string]$b.launchArgs) {
        if ($b.process -eq 'larp') { $b.launchArgs = 'run "{game}" --execute --console series-s' }
        elseif ($b.process -eq 'clancy' -or $engine -eq 'clancy') { $b.launchArgs = 'run "{game}" --execute --console series-s' }
        elseif ($b.process -like 'victory*' -or $b.process -eq 'darner') { $b.launchArgs = 'run "{game}" --execute' }
    }
    if ($b.process -eq 'clancy' -or $engine -eq 'clancy') {
        $b | Add-Member -NotePropertyName saveFamily -NotePropertyValue 'larp' -Force
        $b | Add-Member -NotePropertyName engine -NotePropertyValue 'clancy' -Force
    }
    Save-Config
    Add-LogT 'log.customExeSet' @($b.exe)
    return $true
}

function Start-SelectedGame {
    $b = Get-Build
    if ($b -and $b.requiresGpu) {
        $needGpu = ([string]$b.requiresGpu).ToLowerInvariant()
        $detectedGpu = Get-DetectedGpuVendor
        if ($detectedGpu -and $needGpu -and $detectedGpu -ne $needGpu) {
            $ans = Show-Confirm (T 'app.title') ((T 'msg.gpuMismatch') -f $needGpu.ToUpperInvariant(), $detectedGpu.ToUpperInvariant())
            if ($ans -ne 'Yes') { return }
        }
    }
    if ($b -and $b.custom) {
        try { Initialize-CustomBuild $b } catch { }
    }
    if (-not (Test-GameDir ([string]$script:cfg.gameDir))) {
        Ensure-GameDir
        if (-not (Test-GameDir ([string]$script:cfg.gameDir))) { return }
    }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Add-LogT 'msg.gameOpen'; return }
    $exeCheck = Get-ExePath $b
    if (-not (Test-Path -LiteralPath $exeCheck) -and $b.custom) {
        $null = Resolve-CustomExe $b
        $exeCheck = Get-ExePath $b
    }
    if (-not (Test-Path -LiteralPath $exeCheck)) {
        $manifestCheck = Get-ManifestPath $b
        $canPrepare = $false
        if ($b.precompiled) {
            if ([string]$b.installer -or $b.custom) { $canPrepare = $true }
        } else {
            if ($b.custom -or [string]$b.installer -eq 'source' -or ($manifestCheck -and (Test-Path -LiteralPath $manifestCheck))) { $canPrepare = $true }
        }
        if ($canPrepare) {
            $ans = Show-Confirm (T 'app.title') ((T 'confirm.installMissing') -f $b.name)
            if ($ans -ne 'Yes') { return }
            Prepare-Selected
            if (-not (Test-Path -LiteralPath (Get-ExePath $b))) {
                if ($script:buildProc -and -not $script:buildProc.HasExited) {
                    Show-Notification (T 'app.title') (T 'msg.compiling') 'info' 10
                } else {
                    Add-LogT 'log.exeMissing' @($exeCheck)
                    Show-Notification (T 'app.title') ((T 'msg.exeMissing') -f $b.name) 'warning' 10
                }
                return
            }
        } else {
            Add-LogT 'log.exeMissing' @($exeCheck)
            Show-Notification (T 'app.title') ((T 'msg.exeMissing') -f $b.name) 'warning' 10
            return
        }
    }
    if (-not (Initialize-BuildRuntime $b)) { return }
    try { Repair-ModMenuIfNeeded $b } catch { }
    try { Sync-FamilySaves $b } catch { Add-LogT 'log.savesSyncFail' @($_.Exception.Message) }
    Backup-Saves $b
    $bcpack = [string]$script:cfg.bcpackPath
    if ($bcpack -and (Test-Path -LiteralPath $bcpack)) {
        $env:VICTORY_BCPACK_TABLES = $bcpack
    } else {
        Remove-Item Env:VICTORY_BCPACK_TABLES -ErrorAction SilentlyContinue
        if ([string]$b.installer -eq 'bogdy') {
            # Bogdy 3.x ships the BCPack tables built in and no longer reads VICTORY_BCPACK_TABLES; only older builds need the file.
            $bv = ''
            try { $bv = [string](Get-BuildVersion $b) } catch { }
            $bvMajor = 0
            if ($bv -match '(\d+)') { try { $bvMajor = [int]$Matches[1] } catch { } }
            if ($bvMajor -gt 0 -and $bvMajor -lt 3) {
                Show-Notification (T 'app.title') (T 'msg.bcpackMissing') 'warning' 12
            }
        }
    }
    Check-BuildUpdate $b
    Start-TelemetryOverlay $b
    if ($b.custom -or $b.envData) {
        # Le build custom/exe non passano dallo script: forziamo qui
        # le stesse cartelle dati/cache usate dall'importatore dei salvataggi.
        $homePath = Get-HomePath $b
        if ($homePath) {
            $dataDir = Join-Path $homePath $b.data
            $cacheDir = Join-Path $homePath $b.cache
            New-Item -ItemType Directory -Force -Path $dataDir, $cacheDir | Out-Null
            $repoData = Join-Path (Get-RepoPath $b) 'data'
            if ($repoData -ne $dataDir -and (Test-Path -LiteralPath $repoData) -and -not (Get-ChildItem -LiteralPath $dataDir -Force -ErrorAction SilentlyContinue)) {
                try {
                    Copy-Item -Path (Join-Path $repoData '*') -Destination $dataDir -Recurse -Force -ErrorAction SilentlyContinue
                    Add-LogT 'log.savesMigrated' @($repoData, $dataDir)
                } catch { }
            }
            $env:VICTORY_GAME_DIR = [string]$script:cfg.gameDir
            $env:VICTORY_DATA_DIR = $dataDir
            $env:VICTORY_CACHE_DIR = $cacheDir
            $env:VICTORY_CONFIG = Join-Path $homePath 'victory.toml'
            $exeBase = ''
            try { $exeBase = [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) } catch { }
            if ($b.engine -eq 'darner' -or $b.process -eq 'darner' -or $exeBase -eq 'darner' -or -not (Test-Path -LiteralPath $env:VICTORY_CONFIG)) {
                Remove-Item Env:VICTORY_CONFIG -ErrorAction SilentlyContinue
            }
            $env:VICTORY_REPO_DIR = (Get-RepoPath $b)
            $env:VICTORY_HOME_DIR = $homePath
            $env:LARP_DATA_DIR = $dataDir
            $env:LARP_CACHE_DIR = $cacheDir
            if ($b.engine -eq 'darner' -or $b.process -eq 'darner' -or [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) -eq 'darner') {
                $env:DARNER_GAME_DIR = [string]$script:cfg.gameDir
                $env:DARNER_HOME = $homePath
                $env:DARNER_CACHE_DIR = $cacheDir
                if (-not $env:DARNER_LOG) { $env:DARNER_LOG = 'warn' }
            }
            if ($b.engine -eq 'larp' -or $b.process -eq 'larp' -or [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) -eq 'larp') {
                Sync-LarpRuntimeLibs $b
                $exeDir = Split-Path -Parent (Get-ExePath $b)
                if (Test-Path -LiteralPath (Join-Path $exeDir 'fsr')) { $env:LARP_FSR_PATH = Join-Path $exeDir 'fsr' }
                if (Test-Path -LiteralPath (Join-Path $exeDir 'dlss')) { $env:LARP_DLSS_PATH = Join-Path $exeDir 'dlss' }
            }
            if ((Test-BogdyBuild $b) -or $b.engine -eq 'victory' -or $b.process -like 'victory*' -or $exeBase -like 'victory*') {
                # Victory Bogdy 3.x (and forks of the same runtime) reads BOGDY_* variables; without BOGDY_FSR_PATH the
                # engine refuses the FidelityFX runtime and silently falls back to the title's own upscaler (TAAU).
                $bogdyExeDir = Split-Path -Parent (Get-ExePath $b)
                if ($bogdyExeDir) {
                    $bogdyFsr = Join-Path $bogdyExeDir 'fsr'
                    if (Test-Path -LiteralPath (Join-Path $bogdyFsr 'amd_fidelityfx_loader_dx12.dll')) { $env:BOGDY_FSR_PATH = $bogdyFsr }
                    $bogdyXess = Join-Path $bogdyExeDir 'xess'
                    if (Test-Path -LiteralPath (Join-Path $bogdyXess 'libxess.dll')) { $env:BOGDY_XESS_PATH = $bogdyXess }
                }
                $env:BOGDY_DATA_DIR = $dataDir
                $env:BOGDY_CACHE_DIR = $cacheDir
                if ([string]$script:cfg.gameDir) { $env:BOGDY_GAME_DIR = [string]$script:cfg.gameDir }
            }
            if ($b.engine -eq 'kestrel' -or $b.process -like 'kestrel*' -or [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) -like 'kestrel*') {
                # Kestrel-Next: KN_* variables with LARP_* fallback; clear inherited overrides first.
                foreach ($k in @(Get-ChildItem Env: -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'KN_*' -and $_.Name -notlike 'KN_AMBIENT*' })) {
                    Remove-Item -LiteralPath ('Env:' + $k.Name) -ErrorAction SilentlyContinue
                }
                Remove-Item Env:VICTORY_CONFIG -ErrorAction SilentlyContinue
                Remove-Item Env:DARNER_CONFIG -ErrorAction SilentlyContinue
                $knRepo = Get-RepoPath $b
                $knExeDir = Split-Path -Parent (Get-ExePath $b)
                $env:KN_GAME_DIR = [string]$script:cfg.gameDir
                $env:KN_CACHE_DIR = $cacheDir
                $env:KN_DATA_DIR = $dataDir
                $env:KN_LOG = 'info'
                $env:KN_DISPLAY_MODE = 'borderless'
                $env:KN_RECOMP = '1'
                $env:KN_CONTROLS = 'mnk'
                $env:KN_PROMPTS = 'auto'
                foreach ($pair in @(@('KN_FSR_PATH', 'fsr'), @('KN_DLSS_PATH', 'dlss'), @('KN_XESS_PATH', 'xess'))) {
                    $p = Join-Path $knExeDir $pair[1]
                    if (Test-Path -LiteralPath $p) { Set-Item -Path ('Env:' + $pair[0]) -Value $p }
                }
                foreach ($cand in @((Join-Path $knRepo 'controls.ini'), (Join-Path $knRepo 'scripts\controls.ini'))) {
                    if (Test-Path -LiteralPath $cand) { $env:KN_CONTROLS_INI = $cand; break }
                }
            }
            if ($b.engine -eq 'clancy' -or [string]$b.process -eq 'clancy' -or $exeBase -eq 'clancy' -or (Test-ClancyBuild $b)) {
                $env:CLANCY_GAME_DIR = [string]$script:cfg.gameDir
                $env:CLANCY_DATA_DIR = $dataDir
                $env:CLANCY_CACHE_DIR = $cacheDir
                # Sensible defaults for a direct launch; build user.env can override them.
                $env:CLANCY_DISPLAY_SIZE = 'host'
                $env:CLANCY_DISPLAY_MODE = 'borderless'
                $env:CLANCY_FRAME_RATE = '60'
                $clancyLocalData = Join-Path $env:LOCALAPPDATA 'clancy\data'
                if ((Test-Path -LiteralPath $clancyLocalData) -and -not (Get-ChildItem -LiteralPath $dataDir -Force -ErrorAction SilentlyContinue)) {
                    try {
                        Copy-Item -Path (Join-Path $clancyLocalData '*') -Destination $dataDir -Recurse -Force -ErrorAction SilentlyContinue
                        Add-LogT 'log.savesMigrated' @($clancyLocalData, $dataDir)
                    } catch { }
                }
            }
        }
    }
    Apply-LarpLaunchOptions $b
    try { Apply-OptimizeUserEnv $b } catch { }
    foreach ($odef in @(Get-OptimizeOptionDefs $b)) { Remove-Item -Path ("Env:" + [string]$odef.env) -ErrorAction SilentlyContinue }
    $optimizeEnv = Get-OptimizeEnvMap $b
    foreach ($oek in $optimizeEnv.Keys) { Set-Item -Path ("Env:" + $oek) -Value ([string]$optimizeEnv[$oek]) }
    $optEnv = Get-LaunchEnvMap $b
    foreach ($ek in $optEnv.Keys) {
        if ($null -eq $optEnv[$ek]) { Remove-Item -Path ("Env:" + $ek) -ErrorAction SilentlyContinue }
        else { Set-Item -Path ("Env:" + $ek) -Value ([string]$optEnv[$ek]) }
    }
    $isVodkaFamily = ([string]$b.installer -eq 'vodka' -or [string]$b.engine -eq 'vodka' -or [string]$b.process -like 'vodka*')
    if ($isVodkaFamily) {
        # Stessi percorsi runtime che imposta play.ps1 di VODKA.
        $exeDir = Split-Path -Parent (Get-ExePath $b)
        if ($exeDir -and (Test-Path -LiteralPath $exeDir)) {
            foreach ($pair in @(@('LARP_FSR_PATH', 'fsr'), @('LARP_DLSS_PATH', 'dlss'), @('LARP_XESS_PATH', 'xess'), @('LARP_STREAMLINE_DIR', 'streamline'))) {
                $dir = Join-Path $exeDir $pair[1]
                if (Test-Path -LiteralPath $dir) { Set-Item -Path ('Env:' + $pair[0]) -Value $dir }
            }
            $mfgDll = Join-Path $exeDir 'mfg\MFGUnlocker.dll'
            if (Test-Path -LiteralPath $mfgDll) { Set-Item -Path 'Env:LARP_MFG_UNLOCKER' -Value $mfgDll }
        }
    }
    try {
        $userEnvKeys = @(Import-BuildUserEnv $b)
        if ($userEnvKeys.Count -gt 0) { Add-Log ('user.env: ' + ($userEnvKeys -join ', ')) }
    } catch { Add-Log ('user.env: ' + $_.Exception.Message) }
    if ([string]$b.installer -eq 'larpcity' -or $script:buildId -eq 'larpcity') {
        try { Set-LarpCityDisplayPatch $b } catch { }
        $bd = Get-LaunchOptionDefs $b | Where-Object { [string]$_.id -eq 'borderless' } | Select-Object -First 1
        $borderOn = $bd -and (Get-LaunchOptionState $b $bd).Enabled
        if ($borderOn) {
            $env:SPECTRE_DISPLAY_MODE = 'borderless'
            $env:SPECTRE_BORDERLESS = '1'
        } else {
            Remove-Item Env:SPECTRE_DISPLAY_MODE -ErrorAction SilentlyContinue
            $env:SPECTRE_BORDERLESS = '0'
        }
    }
    $console = if ([string]$b.console -eq 'series-x') { 'series-x' } else { 'series-s' }
    if ($b.launchMode -eq 'script') {
        $script = Join-Path $root $b.launchScript
        if (-not (Test-Path -LiteralPath $script)) { Add-LogT 'log.scriptMissing' @($script); return }
        $env:VICTORY_GAME_DIR = [string]$script:cfg.gameDir
        $env:VICTORY_REPO_DIR = (Get-RepoPath $b)
        $env:VICTORY_HOME_DIR = (Get-HomePath $b)
        Start-HiddenPowerShell "-NoProfile -ExecutionPolicy Bypass -File `"$script`" -NoBackup -NoUpdateCheck -BuildId $script:buildId -Console $console" | Out-Null
        Add-LogT 'log.launching' @($b.name, $console)
    } elseif ($b.launchMode -eq 'exe') {
        $exe = Get-ExePath $b
        if (-not (Test-Path -LiteralPath $exe)) { Add-LogT 'log.exeMissing' @($exe); return }
        $isClancy = ((Test-ClancyBuild $b) -or [string]$b.engine -eq 'clancy' -or [string]$b.process -eq 'clancy')
        if ($isClancy) {
            try { $null = Ensure-ClancyDependencies $b } catch { Add-Log ('clancy deps: ' + $_.Exception.Message) }
            $clancyRoot = Get-ClancyRoot $b
            if ($clancyRoot -and -not (Test-Path -LiteralPath (Join-Path $clancyRoot 'bin\D3D12\D3D12Core.dll'))) {
                Show-Notification (T 'app.title') (T 'msg.clancyNeedsLauncher') 'warning' 12
                $clLauncher = Join-Path $clancyRoot 'Clancy Launcher.exe'
                if (Test-Path -LiteralPath $clLauncher) { try { Start-Process -FilePath $clLauncher -WorkingDirectory $clancyRoot | Out-Null } catch { } }
                return
            }
        }
        $gameExe = Join-Path ([string]$script:cfg.gameDir) 'game_scarlett_master.exe'
        $argLine = [string]$b.launchArgs
        if (-not $argLine -and $isClancy) { $argLine = 'run "{game}" --execute --console ' + $console }
        $sbArgs = @(Get-LaunchOptionCliArgs $b)
        if ($sbArgs.Count -gt 0) { $argLine = (($argLine + ' ' + ($sbArgs -join ' ')).Trim()) }
        $extra = Get-ExtraLaunchArgs $b
        if ($extra) {
            $argLine = (($argLine + ' ' + $extra).Trim())
        }
        if ($argLine) {
            $argLine = $argLine.Replace('{game}', $gameExe).Replace('{gameDir}', [string]$script:cfg.gameDir).Replace('{repo}', (Get-RepoPath $b))
        }
        if ($b.engine -in @('larp', 'victory', 'darner', 'kestrel', 'clancy') -or @('larp', 'victory', 'darner', 'kestrel', 'clancy') -contains [string]$b.process -or [string]$b.process -like 'victory*' -or [string]$b.process -like 'darner*' -or [string]$b.process -like 'kestrel*') {
            if ($argLine -match '--console\s+\S+') {
                $argLine = $argLine -replace '--console\s+\S+', "--console $console"
            } elseif ($argLine -match '^\s*run\b') {
                $argLine = [regex]::Replace($argLine, '^(\s*run)\b', ('$1' + ' --console ' + $console))
            }
        }
        if ($b.custom) {
            $launchHome = Get-HomePath $b
            if (-not $launchHome) { $launchHome = $env:TEMP }
            New-Item -ItemType Directory -Force -Path $launchHome | Out-Null
            $launchOut = Join-Path $launchHome 'launch-out.log'
            $launchErr = Join-Path $launchHome 'launch-err.log'
            if ($argLine) {
                Start-Process -FilePath $exe -ArgumentList $argLine -WorkingDirectory (Get-RepoPath $b) -RedirectStandardOutput $launchOut -RedirectStandardError $launchErr | Out-Null
            } else {
                Start-Process -FilePath $exe -WorkingDirectory (Get-RepoPath $b) -RedirectStandardOutput $launchOut -RedirectStandardError $launchErr | Out-Null
            }
        } elseif ($argLine) {
            Start-Process -FilePath $exe -ArgumentList $argLine -WorkingDirectory (Get-RepoPath $b) | Out-Null
        } else {
            Start-Process -FilePath $exe -WorkingDirectory (Get-RepoPath $b) | Out-Null
        }
        Add-LogT 'log.launching' @($b.name, $console)
    } elseif ($b.launchMode -eq 'external') {
        $scriptPath = [string]$b.launchScript
        if ($scriptPath -and -not [IO.Path]::IsPathRooted($scriptPath)) {
            $scriptPath = Join-Path (Get-RepoPath $b) $scriptPath
        }
        if (-not $scriptPath -or -not (Test-Path -LiteralPath $scriptPath)) { Add-LogT 'log.scriptMissing' @($scriptPath); return }
        if ($scriptPath -match '(?i)\.ps1$') {
            Start-HiddenPowerShell "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`"" (Get-RepoPath $b) | Out-Null
        } else {
            Start-Process -FilePath 'cmd.exe' -ArgumentList "/c `"$scriptPath`"" -WorkingDirectory (Get-RepoPath $b) -WindowStyle Hidden | Out-Null
        }
        Add-LogT 'log.launching' @($b.name, $console)
    } elseif ($b.launchMode -eq 'minixs') {
        $exe = Get-ExePath $b
        if (-not (Test-Path -LiteralPath $exe)) { Add-LogT 'log.exeMissing' @($exe); return }
        $gameExe = Join-Path ([string]$script:cfg.gameDir) 'game_scarlett_master.exe'
        $fps = '60'
        $fpsDef = Get-LaunchOptionDefs $b | Where-Object { [string]$_.id -eq 'frame_rate' } | Select-Object -First 1
        if ($fpsDef) {
            $fpsState = Get-LaunchOptionState $b $fpsDef
            if ($fpsState.Enabled -and $fpsState.Value) { $fps = [string]$fpsState.Value }
        }
        $args = @('play', ('"' + $gameExe + '"'), $(if ($console -eq 'series-x') { '--series-x' } else { '--series-s' }), '--fps', $fps)
        $args += @(Get-LaunchOptionCliArgs $b)
        $extra = Get-ExtraLaunchArgs $b
        if ($extra) { $args += @($extra -split '\s+' | Where-Object { $_ }) }
        Start-HiddenProcess $exe ($args -join ' ') (Get-RepoPath $b) | Out-Null
        Add-LogT 'log.launching' @($b.name, $console)
    } elseif ($b.launchMode -eq 'vodka') {
        $exe = Get-ExePath $b
        if (-not (Test-Path -LiteralPath $exe)) { Add-LogT 'log.exeMissing' @($exe); return }
        if (-not (Test-VodkaShaderReplace $b)) {
            Add-LogT 'log.vodkaShadersMissing'
            Show-Notification (T 'app.title') (T 'msg.vodkaShadersMissing') 'warning' 14
            return
        }
        $gameExe = Join-Path ([string]$script:cfg.gameDir) 'game_scarlett_master.exe'
        $args = @('run', ('"' + $gameExe + '"'), '--execute', '--console', $console)
        $args += @(Get-LaunchOptionCliArgs $b)
        $extra = Get-ExtraLaunchArgs $b
        if ($extra) { $args += @($extra -split '\s+' | Where-Object { $_ }) }
        $vodkaLogs = Join-Path (Get-RepoPath $b) 'logs'
        New-Item -ItemType Directory -Force -Path $vodkaLogs | Out-Null
        $launchOut = Join-Path $vodkaLogs 'launch-out.log'
        $launchErr = Join-Path $vodkaLogs 'launch-err.log'
        $proc = Start-Process -FilePath $exe -ArgumentList ($args -join ' ') -WorkingDirectory (Get-RepoPath $b) -RedirectStandardOutput $launchOut -RedirectStandardError $launchErr -PassThru -WindowStyle Hidden
        $until = (Get-Date).AddMilliseconds(1500)
        while ((Get-Date) -lt $until) {
            if ($proc.HasExited) { break }
            Start-Sleep -Milliseconds 100
            Pump
        }
        if ($proc.HasExited) {
            $code = $proc.ExitCode
            $detail = ''
            try {
                if (Test-Path -LiteralPath $launchErr) {
                    $lines = @(Get-Content -LiteralPath $launchErr -ErrorAction SilentlyContinue | ForEach-Object { ($_ -replace '\x1b\[[0-9;]*[A-Za-z]', '').Trim() } | Where-Object { $_ })
                    if ($lines.Count -gt 0) { $detail = ($lines | Select-Object -Last 3) -join ' | ' }
                }
            } catch { }
            if ($detail) { Add-Log ("VODKA: " + $detail) }
            Add-LogT 'log.vodkaLaunchFail' @($code, 'logs\launch-err.log')
            Show-Notification (T 'app.title') ((T 'msg.vodkaLaunchFail') -f $code, 'logs\launch-err.log') 'error' 14
            return
        }
        Add-LogT 'log.launching' @($b.name, $console)
    } else {
        $rt = Get-RuntimePath $b
        $launchFile = [string]$b.launchScript
        if ($console -eq 'series-x' -and (Test-Path -LiteralPath (Join-Path $rt 'series-x.cmd'))) {
            $launchFile = 'series-x.cmd'
        } elseif ($console -eq 'series-x') {
            Add-LogT 'log.seriesXMissing'
        }
        $gd = Join-Path $rt 'game-dir.txt'
        $gdNow = if (Test-Path -LiteralPath $gd) { (Get-Content -LiteralPath $gd -TotalCount 1) } else { '' }
        if ($gdNow -ne [string]$script:cfg.gameDir) {
            New-Item -ItemType Directory -Force -Path $rt | Out-Null
            Set-Content -LiteralPath $gd -Value ([string]$script:cfg.gameDir) -Encoding ASCII
        }
        if ($b.forceFsr31) { Add-LogT 'log.fsrForced' }
        $launchPs = Join-Path $rt 'bin\launch.ps1'
        if (Test-Path -LiteralPath $launchPs) {
            # Avvio diretto: niente finestra cmd e niente "pause" del pacchetto.
            $psArgs = "-NoProfile -ExecutionPolicy Bypass -File `"$launchPs`""
            if ($console -eq 'series-s') { $psArgs += ' -SeriesS' }
            $introDef = Get-LaunchOptionDefs $b | Where-Object { [string]$_.id -eq 'intro' } | Select-Object -First 1
            if ($introDef -and (Get-LaunchOptionState $b $introDef).Enabled) { $psArgs += ' -Intro' }
            Start-HiddenPowerShell $psArgs $rt | Out-Null
        } else {
            $cmd = Join-Path $rt $launchFile
            if (-not (Test-Path -LiteralPath $cmd)) { Add-LogT 'msg.larpMissing'; Show-Notification (T 'app.title') ((T 'msg.larpMissing')) 'warning' 8; return }
            Start-HiddenProcess 'cmd.exe' ('/c "' + $cmd + '"') $rt | Out-Null
        }
        Add-LogT 'log.launching' @($b.name, $console)
    }
    Set-Bar 100; Pump
    Start-Sleep -Milliseconds 600
    Set-Bar 0
    Update-Status
}

function Clear-Caches {
    $b = Get-Build
    $ans = Show-Confirm (T 'app.title') ((T 'confirm.clearCaches') -f $b.name)
    if ($ans -ne 'Yes') { return }
    $targets = @()
    $homePath = Get-HomePath $b
    if ($homePath) { foreach ($s in @('shaders','pipelines','images')) { $targets += (Join-Path $homePath (Join-Path $b.cache $s)) } }
    $rt = Get-RuntimePath $b
    if ($rt) { $targets += (Join-Path $rt 'cache') }
    $freed = 0
    foreach ($d in $targets) {
        if (Test-Path -LiteralPath $d) {
            $sz = (Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
            if (-not $sz) { $sz = 0 }
            Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue
            $freed += $sz
        }
    }
    Add-LogT 'log.cacheCleared' @([Math]::Round($freed/1MB,0))
    $script:cacheSizeCache.Clear()
    Update-Status
}

function Rebuild-Selected {
    $b = Get-Build
    if ($b.launchMode -ne 'script') { Add-LogT 'msg.notForBuild'; return }
    $run = Join-Path $root 'RUN-REVICTORY.ps1'
    $bid = $script:buildId
    $con = if ([string]$b.console -eq 'series-x') { 'series-x' } else { 'series-s' }
    $cmd = "& '$run' -Mode translate -BuildId '$bid' -Console '$con'; & '$run' -Mode warm -WarmAll -BuildId '$bid' -Console '$con'"
    Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -NoExit -Command `"$cmd`""
    Add-LogT 'log.rebuildStarted' @($con)
}

function Start-PostCompilePrepare($b) {
    if (-not $b) { return }
    if ([string]$b.launchMode -ne 'script' -or -not $b.translate) { Add-LogT 'msg.prepareSkipped'; return }
    $run = Join-Path $root 'RUN-REVICTORY.ps1'
    $play = Join-Path (Get-RepoPath $b) 'scripts\play.ps1'
    if (-not (Test-Path -LiteralPath $run) -or -not (Test-Path -LiteralPath $play)) { Add-LogT 'msg.prepareSkipped'; return }
    $bid = [string]$script:buildIdRunning
    if (-not $bid) { $bid = [string]$script:buildId }
    $con = if ([string]$b.console -eq 'series-x') { 'series-x' } else { 'series-s' }
    $cmd = "& '$run' -Mode translate -BuildId '$bid' -Console '$con'; & '$run' -Mode warm -WarmAll -BuildId '$bid' -Console '$con'"
    Start-HiddenPowerShell "-NoProfile -ExecutionPolicy Bypass -Command `"$cmd`"" | Out-Null
    Add-LogT 'msg.prepareAfterCommit' @($b.name)
}

function Compile-Selected {
    $b = Get-Build
    $manifest = Get-ManifestPath $b
    $customCanCompile = [bool]$b.custom -and $manifest -and (Test-Path -LiteralPath $manifest)
    if ($b.precompiled -and -not $customCanCompile) { Add-LogT 'msg.precompiled'; return }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Show-Notification (T 'app.title') (T 'msg.closeGameFirst') 'warning' 8; return }
    if ($script:buildProc -and -not $script:buildProc.HasExited) { Add-LogT 'log.compileRunning'; return }
    if (-not $manifest -or -not (Test-Path -LiteralPath $manifest)) { Add-LogT 'log.manifestMissing'; return }
    $homePath = Get-HomePath $b
    if (-not $homePath) { $homePath = $root }
    $logFile = Join-Path $homePath ('build-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
    $script:buildLog = $logFile
    $script:buildLogLines = 0
    $script:buildIdRunning = $script:buildId
    Add-LogT 'msg.compiling'
    Set-Bar 5; Pump
    $cmd = "& '$cargo' build --release --manifest-path '$manifest' *> '$logFile'; exit `$LASTEXITCODE"
    $script:buildProc = Start-HiddenPowerShell "-NoProfile -ExecutionPolicy Bypass -Command `"$cmd`""
    $script:buildTimer.Start()
}

function Set-CustomSourceTag($b, [string]$tag) {
    if (-not $tag) { throw 'tag vuoto' }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { throw 'Chiudi prima il gioco.' }
    $repo = Get-RepoPath $b
    if ($git -and (Test-Path -LiteralPath (Join-Path $repo '.git'))) {
        & $git -C $repo fetch --tags --prune origin 2>&1 | Out-Null
        & $git -C $repo checkout --force $tag 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "checkout del tag $tag non riuscito" }
        Add-LogT 'log.customCheckout' @($tag)
    } elseif ($b.repoUrl) {
        $rt = Join-Path $repo '.runtime'
        $rtBak = "$rt.bak"
        if (Test-Path -LiteralPath $rt) {
            if (Test-Path -LiteralPath $rtBak) { Remove-Item -LiteralPath $rtBak -Recurse -Force -ErrorAction SilentlyContinue }
            Move-Item -LiteralPath $rt -Destination $rtBak -Force
        }
        if (Test-Path -LiteralPath $repo) { Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue }
        Expand-RepoArchive ([string]$b.repoUrl) $repo ("refs/tags/" + $tag)
        if (Test-Path -LiteralPath $rtBak) {
            if (Test-Path -LiteralPath $rt) { Remove-Item -LiteralPath $rt -Recurse -Force -ErrorAction SilentlyContinue }
            Move-Item -LiteralPath $rtBak -Destination $rt -Force
        }
        Add-LogT 'log.customZipTag' @($tag)
    } else {
        throw 'repo non aggiornabile'
    }
    $bi = Get-BuildInfoPath $b
    if ($bi) {
        $keep = @()
        if (Test-Path -LiteralPath $bi) { $keep = @(Get-Content -LiteralPath $bi -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch '^(tag|commit|built|updated)=' }) }
        @($keep + "tag=$tag" + "updated=$((Get-Date).ToString('o'))") | Set-Content -LiteralPath $bi -Encoding ASCII
    }
}

function Write-CustomReleaseManifest($b) {
    $repo = Get-RepoPath $b
    $homePath = Get-HomePath $b
    if (-not $repo -or -not $homePath -or -not (Test-Path -LiteralPath $repo)) { return }
    $preserve = @('data', 'cache', 'logs', 'backups', 'settings.ini', 'options.ini', 'bindings.ini', 'user.ps1', 'user.env', 'game-dir.txt', 'victory.toml', 'mods', '.git', '.runtime', 'runtime-manifest.txt')
    $baseLen = $repo.Length
    $lines = @()
    foreach ($f in @(Get-ChildItem -LiteralPath $repo -Recurse -File -Force -ErrorAction SilentlyContinue)) {
        $rel = $f.FullName.Substring($baseLen).TrimStart('\')
        $top = ($rel -split '\\')[0]
        if ($preserve -contains $top) { continue }
        if ($rel -eq 'runtime-manifest.txt') { continue }
        $lines += $rel
    }
    New-Item -ItemType Directory -Force -Path $homePath | Out-Null
    Set-Content -LiteralPath (Join-Path $homePath 'runtime-manifest.txt') -Value $lines -Encoding UTF8
}

function Test-CustomReleaseFiles($b) {
    $homePath = Get-HomePath $b
    if (-not $homePath) { return $true }
    $manifest = Join-Path $homePath 'runtime-manifest.txt'
    if (-not (Test-Path -LiteralPath $manifest)) { return $true }
    $repo = Get-RepoPath $b
    foreach ($rel in @(Get-Content -LiteralPath $manifest -ErrorAction SilentlyContinue)) {
        if ($rel -and -not (Test-Path -LiteralPath (Join-Path $repo $rel))) { return $false }
    }
    return $true
}

function Install-CustomRelease($b, [string]$tagOverride = '', [switch]$Probe) {
    if (-not $b -or -not $b.updateRepo) { return $false }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        if (-not $Probe) { Show-Notification (T 'app.title') ((T 'msg.closeForUpdate') -f $b.name) 'warning' 8 }
        return $false
    }
    if (-not $Probe) { Add-LogT 'log.downloading' @($b.name); Set-Bar 10; Pump }
    $zip = ''; $stage = ''
    try {
        $rel = if ($tagOverride) { Get-ReleaseByTag $b $tagOverride } else { Get-TargetRelease $b }
        if (-not $rel) { throw 'nessuna release trovata' }
        $tag = [string]$rel.tag_name
        $asset = Select-VendorAsset $b $rel.assets
        if (-not $asset) {
            $asset = $rel.assets | Where-Object { $_.name -match '(?i)\.zip$' -and $_.name -notmatch '(?i)linux|proton' } |
                Sort-Object @{Expression={ -$_.size }} | Select-Object -First 1
        }
        $exeAsset = $null
        if (-not $asset) {
            $exeAsset = $rel.assets | Where-Object { $_.name -match '(?i)\.exe$' } |
                Sort-Object @{Expression={ -$_.size }} | Select-Object -First 1
        }
        if (-not $asset -and -not $exeAsset) { throw 'nessun asset ZIP o EXE nella release' }
        $dest = Get-RepoPath $b
        New-Item -ItemType Directory -Force -Path $dest, (Join-Path $dest 'cache'), (Join-Path $dest 'data') | Out-Null
        if ($asset) {
            $zip = Join-Path $env:TEMP ('custom-release-' + [guid]::NewGuid().ToString('N') + '.zip')
            $stage = Join-Path $env:TEMP ('custom-release-' + [guid]::NewGuid().ToString('N'))
            Invoke-DownloadWithProgress $asset.browser_download_url $zip $asset.name (Get-AssetSha $asset)
            if (-not $Probe) { Set-Bar 55; Pump }
            Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force
            $srcRoot = $stage
            $topDirs = @(Get-ChildItem -LiteralPath $stage -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne '__MACOSX' })
            $topFiles = @(Get-ChildItem -LiteralPath $stage -File -Force -ErrorAction SilentlyContinue)
            if ($topDirs.Count -eq 1 -and $topFiles.Count -eq 0) { $srcRoot = $topDirs[0].FullName }
            $preserve = @('data', 'cache', 'logs', 'backups', 'settings.ini', 'options.ini', 'bindings.ini', 'user.ps1', 'user.env', 'game-dir.txt', 'victory.toml', 'mods', '.git', '.runtime', 'runtime-manifest.txt', 'vise_core.dll', 'xinput1_4.dll', 'vise.ini', 'vise-bundle.json', 'ViceHook.dll', 'ViceHook.ini', 'ViceHook.dll.spectre-disabled', 'ViceHook.ini.spectre-disabled', 'plugins', 'profiles', 'scripts', 'mods_disabled_external', '.vise-manage-manifest.json', '.vise-install-manifest.json', 'vise.log')
            Get-ChildItem -LiteralPath $srcRoot -Force | ForEach-Object {
                if ($preserve -contains $_.Name) { return }
                $target = Join-Path $dest $_.Name
                if ($_.PSIsContainer) {
                    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue }
                    Copy-Item -LiteralPath $_.FullName -Destination $target -Recurse -Force
                } else {
                    Copy-Item -LiteralPath $_.FullName -Destination $target -Force
                }
            }
        } elseif ($exeAsset) {
            $targetName = if ([string]$b.exe) { [IO.Path]::GetFileName([string]$b.exe) } else { $exeAsset.name }
            $target = Join-Path $dest $targetName
            Invoke-DownloadWithProgress $exeAsset.browser_download_url $target $exeAsset.name (Get-AssetSha $exeAsset)
        }
        $exeFile = $null
        if ([string]$b.exe) {
            $pref = Join-Path $dest ([string]$b.exe)
            if (Test-Path -LiteralPath $pref) { $exeFile = Get-Item -LiteralPath $pref }
        }
        if (-not $exeFile) {
            $exes = @(Get-ChildItem -LiteralPath $dest -Recurse -File -Filter '*.exe' -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -notmatch '(?i)unins|launcher|setup|install|crash|update' })
            if ($exes.Count -eq 0) { $exes = @(Get-ChildItem -LiteralPath $dest -Recurse -File -Filter '*.exe' -ErrorAction SilentlyContinue) }
            $exeFile = $exes | Sort-Object @{Expression={ if ($_.Name -match '(?i)larp|victory|vodka|minixs') { 0 } else { 1 } }}, @{Expression={ -$_.Length }} | Select-Object -First 1
        }
        if (-not $exeFile) { throw 'nessun eseguibile trovato nella release' }
        $relExe = $exeFile.FullName.Substring($dest.Length).TrimStart('\')
        $b.exe = $relExe
        $process = [IO.Path]::GetFileNameWithoutExtension($exeFile.Name)
        $b.process = $process
        $b.launchMode = 'exe'
        $eng = Get-CustomEngine $b
        if ((Test-ClancyBuild $b) -or $eng -eq 'clancy' -or $process -eq 'clancy') {
            if (Test-Path -LiteralPath (Join-Path $dest 'bin\clancy.exe')) { $b.exe = 'bin\clancy.exe' }
            $b.process = 'clancy'
            $b.launchMode = 'exe'
            $b.launchArgs = 'run "{game}" --execute --console series-s'
            $b.saveFamily = 'larp'
            $b | Add-Member -NotePropertyName engine -NotePropertyValue 'clancy' -Force
        } elseif ($eng -eq 'larp' -or $process -eq 'larp') {
            $b.launchArgs = 'run "{game}" --execute --console series-s'
            $b.saveFamily = 'larp'
        } elseif ($eng -eq 'vodka' -or $process -like 'vodka*') {
            $b.launchArgs = 'run "{game}" --execute --console series-s'
            $b.saveFamily = 'larp'
        } elseif ($eng -eq 'darner' -or $process -eq 'darner') {
            $b.launchArgs = 'run "{game}" --execute'
            $b.saveFamily = 'victory'
        } elseif ($eng -eq 'victory' -or $process -like 'victory*') {
            $b.launchArgs = 'run "{game}" --execute'
            $b.saveFamily = 'victory'
        } else {
            $b.launchArgs = ''
            if (-not $b.saveFamily) { $b.saveFamily = 'victory' }
        }
        try { Initialize-CustomBuild $b } catch { }
        Write-CustomReleaseManifest $b
        $bi = Get-BuildInfoPath $b
        if ($bi) {
            @("version=$(($tag -replace '^[vV](?=\d)', ''))", "tag=$tag", "installed=$((Get-Date).ToString('o'))", "exe=$relExe") | Set-Content -LiteralPath $bi -Encoding ASCII
        }
        Save-Config
        if (-not $Probe) {
            try { if (Test-ClancyBuild $b) { $null = Ensure-ClancyDependencies $b } } catch { Add-Log ('clancy deps: ' + $_.Exception.Message) }
            try { Repair-ModMenuIfNeeded $b } catch { }
            Set-Bar 100; Pump
            $script:buildUpdateTags.Remove($script:buildId)
            try { Update-DefaultBuildList } catch { }
            Add-LogT 'log.customUpdatedTag' @($tag, $exeFile.Name)
            Update-Status
            Show-Notification (T 'app.title') ((T 'msg.runtimeUpdated') -f $b.name, $tag) 'info' 8
        }
        return $true
    } catch {
        Add-LogT 'log.customInstallFail' @($_.Exception.Message)
        if (-not $Probe) {
            Show-Notification (T 'app.title') (((T 'msg.updateFail') -f $b.name) + $_.Exception.Message) 'error' 10
            Set-Bar 0
        }
        return $false
    } finally {
        if ($zip) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
        if ($stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Update-PrecompiledCustom($b, [string]$tagOverride = '') {
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Add-LogT 'msg.closeGameFirst'; return }
    $chan = if ([string]$b.channel -eq 'pre') { 'pre-release/RC' } else { 'stabile' }
    Add-LogT 'log.updatingFromChannel' @($b.name, $chan)
    $zip = ''
    $stage = ''
    try {
        $rel = $null
        if ($tagOverride) {
            $rel = Get-ReleaseByTag $b $tagOverride
        } else {
            $rel = Get-TargetRelease $b
        }
        if (-not $rel) { throw 'nessuna release trovata' }
        $tag = if ($tagOverride) { $tagOverride } else { [string]$rel.tag_name }
        if (-not [string]$b.gpuVendor) {
            $detected = Get-DetectedGpuVendor
            if ($detected) { $b | Add-Member -NotePropertyName gpuVendor -NotePropertyValue $detected -Force; Save-Config }
        }
        $asset = Select-VendorAsset $b $rel.assets
        if (-not $asset) { $asset = $rel.assets | Where-Object { $_.name -match '\.zip$' } | Sort-Object @{Expression={ -$_.size }} | Select-Object -First 1 }
        if (-not $asset) { throw 'nessun asset zip nella release' }
        $zip = Join-Path $env:TEMP ('custom-pre-' + [guid]::NewGuid().ToString('N') + '.zip')
        $stage = Join-Path $env:TEMP ('custom-pre-' + [guid]::NewGuid().ToString('N'))
        Invoke-DownloadWithProgress $asset.browser_download_url $zip $asset.name (Get-AssetSha $asset)
        Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force
        $exeName = [IO.Path]::GetFileName([string]$b.exe)
        $cand = Get-ChildItem -LiteralPath $stage -Recurse -File -Filter $exeName -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $cand) { $cand = Get-ChildItem -LiteralPath $stage -Recurse -File -Filter '*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1 }
        if (-not $cand) { throw 'exe non trovato nello zip' }
        $destExe = Get-ExePath $b
        $destDir = Split-Path -Parent $destExe
        New-Item -ItemType Directory -Force -Path $destDir | Out-Null
        Copy-Item -LiteralPath $cand.FullName -Destination $destExe -Force
        foreach ($n in @('fsr', 'dlss', 'D3D12', 'shader-replace')) {
            $src = Get-ChildItem -LiteralPath $stage -Recurse -Directory -Filter $n -ErrorAction SilentlyContinue |
                Where-Object { $_.Parent.Name -ieq 'bin' } | Select-Object -First 1
            if ($src) {
                $t = Join-Path $destDir $n
                if ((Test-ClancyBuild $b -or [string]$b.engine -eq 'clancy') -and ($n -in @('fsr', 'D3D12'))) {
                    New-Item -ItemType Directory -Force -Path $t | Out-Null
                    Copy-Item -Path (Join-Path $src.FullName '*') -Destination $t -Recurse -Force -ErrorAction SilentlyContinue
                } else {
                    if (Test-Path -LiteralPath $t) { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
                    Copy-Item -LiteralPath $src.FullName -Destination $t -Recurse -Force
                }
            }
        }
        if (Test-ClancyBuild $b -or [string]$b.engine -eq 'clancy') {
            try { $null = Ensure-ClancyDependencies $b } catch { }
        }
        $bi = Get-BuildInfoPath $b
        if ($bi) { @("tag=$tag", "updated=$((Get-Date).ToString('o'))") | Set-Content -LiteralPath $bi -Encoding ASCII }
        Add-LogT 'log.customUpdatedTag' @($tag, $cand.Name)
        Update-Status
    } catch {
        Add-LogT 'log.customUpdate' @($_.Exception.Message)
    } finally {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Install-ReleaseFromLink {
    $b = Get-Build
    if (-not $b -or -not $b.custom) {
        Show-Notification (T 'app.title') ((T 'msg.releaseOnlyCustom')) 'warning' 8
        return
    }
    $text = ([string]$ui.TxtReleaseUrl.Text).Trim()
    if (-not $text) {
        Show-Notification (T 'app.title') ((T 'msg.releaseUrlInvalid')) 'warning' 8
        return
    }
    $tag = ''
    $owner = ''
    $repoName = ''
    if ($text -match '(?:github|codefloe)\.com/([^/]+)/([^/]+)/releases/tag/([^/?#]+)') {
        $owner = $Matches[1]; $repoName = $Matches[2]; $tag = $Matches[3]
    } elseif ($text -match '(?:github|codefloe)\.com/([^/]+)/([^/]+)/releases/download/([^/?#]+)/') {
        $owner = $Matches[1]; $repoName = $Matches[2]; $tag = $Matches[3]
    } elseif ($text -match '^[A-Za-z0-9._-]+$') {
        $tag = $text
    } else {
        Show-Notification (T 'app.title') ((T 'msg.releaseUrlInvalid')) 'warning' 8
        return
    }
    if ($owner -and $b.updateRepo -and ("$owner/$repoName" -ne [string]$b.updateRepo)) {
        $ans = Show-Confirm (T 'app.title') (((T 'msg.releaseRepoMismatch') -f "$owner/$repoName", [string]$b.updateRepo))
        if ($ans -ne 'Yes') { return }
    }
    try {
        Add-LogT 'log.installingRelease' @($tag, $b.name)
        if ($b.precompiled) {
            Install-CustomRelease $b $tag
            Add-LogT 'log.releaseInstalled' @($tag)
        } else {
            Set-CustomSourceTag $b $tag
            Compile-Selected
            Add-LogT 'log.releaseSetCompile' @($tag)
        }
        $ui.TxtReleaseUrl.Text = ''
        Update-Status
    } catch {
        Add-LogT 'log.releaseInstallFail' @($_.Exception.Message)
        Show-Notification (T 'app.title') (((T 'msg.releaseInstallFail') + $_.Exception.Message)) 'error' 10
    }
}

function Install-BogdyBuild($b) {
    if (-not $b) { return }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        Add-LogT 'msg.closeForUpdate' @($b.name)
        Show-Notification (T 'app.title') ((T 'msg.closeForUpdate') -f $b.name) 'warning' 8
        return
    }
    Add-LogT 'log.downloading' @($b.name)
    Set-Bar 10; Pump
    $zip = ''
    $stage = ''
    $partsDir = ''
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rel = Get-TargetRelease $b
        if (-not $rel) { throw 'nessuna release trovata' }
        $tag = [string]$rel.tag_name
        $assets = @($rel.assets)
        # Optional SHA256SUMS.txt from the release for per-part and combined-zip verification.
        $shaMap = @{}
        $sumAsset = $assets | Where-Object { $_.name -match '(?i)^sha256(sum)?s?\.txt$' } | Select-Object -First 1
        if ($sumAsset) {
            try {
                $sumContent = (Invoke-WebRequest -Uri $sumAsset.browser_download_url -UseBasicParsing -TimeoutSec 25).Content
                if ($sumContent -is [byte[]]) { $sumContent = [Text.Encoding]::UTF8.GetString($sumContent) }
                foreach ($ln in ([string]$sumContent -split "`r?`n")) {
                    if ($ln -match '^\s*([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$') {
                        $shaMap[$Matches[2].Trim().ToLowerInvariant()] = $Matches[1].ToLowerInvariant()
                    }
                }
            } catch { }
        }
        $zips = @($assets | Where-Object { $_.name -match '(?i)\.zip$' })
        if ($b.assetFilter) { $zips = @($zips | Where-Object { Test-ReleaseAssetName $_.name $b }) }
        $asset = $zips | Sort-Object { -$_.size } | Select-Object -First 1
        # Split archives (.zip.001, .zip.002, ...) used by newer releases.
        $partGroups = @{}
        foreach ($pa in @($assets | Where-Object { $_.name -match '(?i)\.zip\.\d{3}$' })) {
            if ($b.assetFilter -and -not (Test-ReleaseAssetName $pa.name $b)) { continue }
            $m = [regex]::Match([string]$pa.name, '^(?i)(.+\.zip)\.(\d{3})$')
            if (-not $m.Success) { continue }
            $baseZip = $m.Groups[1].Value.ToLowerInvariant()
            if (-not $partGroups.ContainsKey($baseZip)) { $partGroups[$baseZip] = @() }
            $partGroups[$baseZip] += [pscustomobject]@{ Index = [int]$m.Groups[2].Value; Asset = $pa }
        }
        $partGroup = @()
        $baseZipName = ''
        if ($partGroups.Count -gt 0) {
            $baseZipName = ([string]($partGroups.Keys | Sort-Object | Select-Object -First 1))
            if ($baseZipName -notmatch 'x86-64-v3') {
                $withV3 = @($partGroups.Keys | Where-Object { $_ -match 'x86-64-v3' } | Select-Object -First 1)
                if ($withV3.Count -gt 0) { $baseZipName = [string]$withV3[0] }
            }
            $partGroup = @($partGroups[$baseZipName] | Sort-Object Index)
        }
        $exeAsset = $assets | Where-Object { $_.name -match '(?i)victory.*\.exe$' } | Select-Object -First 1
        $dest = Get-RepoPath $b
        New-Item -ItemType Directory -Force -Path $dest | Out-Null
        $needExtract = $false
        if ($partGroup.Count -gt 0) {
            $zip = Join-Path $env:TEMP ('bogdy-' + [guid]::NewGuid().ToString('N') + '.zip')
            $stage = Join-Path $env:TEMP ('bogdy-' + [guid]::NewGuid().ToString('N'))
            $partsDir = Join-Path $env:TEMP ('bogdy-parts-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Force -Path $partsDir | Out-Null
            $out = [IO.File]::Create($zip)
            try {
                $idx = 0
                foreach ($part in $partGroup) {
                    $idx++
                    $pa = $part.Asset
                    $pname = [string]$pa.name
                    $destPart = Join-Path $partsDir $pname
                    $psha = if ($shaMap.ContainsKey($pname.ToLowerInvariant())) { $shaMap[$pname.ToLowerInvariant()] } else { Get-AssetSha $pa }
                    Invoke-DownloadWithProgress $pa.browser_download_url $destPart $pname $psha
                    $in = [IO.File]::OpenRead($destPart)
                    try {
                        $buf = New-Object byte[] 1048576
                        while ($true) {
                            $n = $in.Read($buf, 0, $buf.Length)
                            if ($n -le 0) { break }
                            $out.Write($buf, 0, $n)
                        }
                    } finally { $in.Dispose() }
                    Remove-Item -LiteralPath $destPart -Force -ErrorAction SilentlyContinue
                    $pct = 25 + [int](30 * $idx / $partGroup.Count)
                    Set-Bar $pct; Pump
                }
            } finally { $out.Dispose() }
            if ($baseZipName -and $shaMap.ContainsKey($baseZipName)) {
                $want = $shaMap[$baseZipName]
                $got = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
                if ($got -ne $want) { throw "SHA256 ZIP non valido ($baseZipName)" }
            }
            $needExtract = $true
        } elseif ($asset) {
            $zip = Join-Path $env:TEMP ('bogdy-' + [guid]::NewGuid().ToString('N') + '.zip')
            $stage = Join-Path $env:TEMP ('bogdy-' + [guid]::NewGuid().ToString('N'))
            $zsha = Get-AssetSha $asset
            if (-not $zsha -and $shaMap.ContainsKey(([string]$asset.name).ToLowerInvariant())) { $zsha = $shaMap[([string]$asset.name).ToLowerInvariant()] }
            Invoke-DownloadWithProgress $asset.browser_download_url $zip $asset.name $zsha
            $needExtract = $true
        } elseif ($exeAsset) {
            $target = Join-Path $dest 'victory-amd.exe'
            $esha = Get-AssetSha $exeAsset
            if (-not $esha -and $shaMap.ContainsKey(([string]$exeAsset.name).ToLowerInvariant())) { $esha = $shaMap[([string]$exeAsset.name).ToLowerInvariant()] }
            Invoke-DownloadWithProgress $exeAsset.browser_download_url $target $exeAsset.name $esha
        } else {
            throw 'nessun asset ZIP o EXE nella release'
        }
        if ($needExtract) {
            Set-Bar 58; Pump
            Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force
            $srcRoot = $stage
            if (-not (Get-ChildItem -LiteralPath $srcRoot -File -Filter 'victory*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1)) {
                $sub = Get-ChildItem -LiteralPath $stage -Directory -ErrorAction SilentlyContinue |
                    Where-Object { Get-ChildItem -LiteralPath $_.FullName -File -Filter 'victory*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1 } |
                    Select-Object -First 1
                if ($sub) { $srcRoot = $sub.FullName }
            }
            $preserve = @('data', 'cache', 'logs', 'backups', 'victory.toml', 'vise_core.dll', 'xinput1_4.dll', 'vise.ini', 'vise-bundle.json', 'ViceHook.dll', 'ViceHook.ini', 'ViceHook.dll.spectre-disabled', 'ViceHook.ini.spectre-disabled', 'plugins', 'profiles', 'scripts', 'mods_disabled_external', '.vise-manage-manifest.json', '.vise-install-manifest.json', 'vise.log')
            Get-ChildItem -LiteralPath $srcRoot -Force | ForEach-Object {
                if ($preserve -contains $_.Name) { return }
                $target = Join-Path $dest $_.Name
                if ($_.PSIsContainer) {
                    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue }
                    Copy-Item -LiteralPath $_.FullName -Destination $target -Recurse -Force
                } else {
                    Copy-Item -LiteralPath $_.FullName -Destination $target -Force
                }
            }
        }

        if (Test-Path -LiteralPath (Join-Path $dest 'vise_core.dll')) { Disable-BogdyBundledMods $dest }
        $exeFile = Get-ChildItem -LiteralPath $dest -Recurse -File -Filter 'victory*.exe' -ErrorAction SilentlyContinue |
            Sort-Object @{Expression={ if ($_.Name -match 'amd') { 0 } else { 1 } }}, @{Expression={ $_.FullName.Split('\').Count }} |
            Select-Object -First 1
        if (-not $exeFile) { throw 'victory*.exe non trovato dopo l''estrazione' }
        $relExe = $exeFile.FullName.Substring($dest.Length).TrimStart('\')
        $b.exe = $relExe
        if ($exeFile.Name -match 'amd') { $b.process = 'victory-amd' } else { $b.process = 'victory' }
        $b.launchArgs = 'run "{game}" --execute'
        $ver = ($tag -replace '^v', '')
        $bi = Get-BuildInfoPath $b
        $sha = (Get-FileHash -LiteralPath $exeFile.FullName -Algorithm SHA256).Hash
        $lines = @("version=$ver", "tag=$tag", "installed=$((Get-Date).ToString('o'))", "exe=$relExe", "exe_sha256=$sha", 'note=settings preserved')
        Set-Content -LiteralPath $bi -Value $lines -Encoding ASCII
        Save-Config
        Set-Bar 100; Pump
        $script:buildUpdateTags.Remove($script:buildId)
        try { Update-DefaultBuildList } catch { }
        try { Repair-ModMenuIfNeeded $b } catch { }
        Add-LogT 'log.updated' @($b.name, "$tag ($relExe)")
        Update-Status
        Show-Notification (T 'app.title') ((T 'msg.bogdyUpdated') -f $b.name, $tag) 'info' 8
    } catch {
        Add-Log ("$($b.name): " + $_.Exception.Message)
        Show-Notification (T 'app.title') (((T 'msg.updateFail') -f $b.name) + $_.Exception.Message) 'error' 10
        Set-Bar 0
    } finally {
        if ($zip) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
        if ($stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
        if ($partsDir) { Remove-Item -LiteralPath $partsDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Get-VodkaRuntimeMissingFiles($b) {
    $repo = Get-RepoPath $b
    $required = @('D3D12\D3D12Core.dll', 'fsr\amd_fidelityfx_loader_dx12.dll', 'SDL3.dll')
    $vendor = [string]$b.gpuVendor
    if (-not $vendor) { $vendor = Get-DetectedGpuVendor }
    if ($vendor -eq 'nvidia') { $required += @('dlss\nvngx_dlss.dll', 'streamline\sl.interposer.dll') }
    $missing = @()
    foreach ($f in $required) {
        if (-not (Test-Path -LiteralPath (Join-Path $repo $f))) { $missing += $f }
    }
    return $missing
}

function Test-VodkaRuntimeFiles($b) {
    return (@(Get-VodkaRuntimeMissingFiles $b).Count -eq 0)
}

function Test-VodkaShaderReplace($b) {
    $repo = Get-RepoPath $b
    $sr = Join-Path $repo 'shader-replace'
    if (-not (Test-Path -LiteralPath $sr)) { return $false }
    return [bool](Get-ChildItem -LiteralPath $sr -File -ErrorAction SilentlyContinue | Select-Object -First 1)
}

function Initialize-VodkaRuntime($b, [switch]$Force) {
    $repo = Get-RepoPath $b
    $script = Join-Path $repo 'scripts\get-runtimes.ps1'
    if (-not $Force -and (Test-VodkaRuntimeFiles $b)) { return $true }
    if ($script:vodkaRuntimeInstalling) { return $false }
    if (-not (Test-Path -LiteralPath $script)) { return $false }
    Add-LogT 'log.vodkaRuntimes'
    $vendor = [string]$b.gpuVendor
    if (-not $vendor) { $vendor = Get-DetectedGpuVendor }
    $components = if ($vendor -eq 'nvidia') {
        @('D3D12', 'DLSS', 'Streamline', 'MFG', 'FSR', 'XeSS', 'SDL3')
    } else {
        @('Shaders', 'D3D12', 'FSR', 'SDL3')
    }
    # La build NVIDIA non ha il componente Shaders: passarlo fa fallire subito lo script.
    $scriptText = Get-Content -LiteralPath $script -Raw -ErrorAction SilentlyContinue
    if (($components -contains 'Shaders') -and ($scriptText -notmatch '(?im)^\s*[''"]?Shaders[''"]?\s*=\s*@\{')) {
        $components = @($components | Where-Object { $_ -ne 'Shaders' })
    }
    $componentList = ($components | ForEach-Object { "'$_'" }) -join ','
    $logsDir = Join-Path $repo 'logs'
    New-Item -ItemType Directory -Force -Path $logsDir | Out-Null
    $logFile = Join-Path $logsDir 'vodka-runtimes.log'
    $wrapper = Join-Path $env:TEMP ('spectre-vodka-runtimes-' + [guid]::NewGuid().ToString('N') + '.ps1')
    $sc = $script.Replace("'", "''")
    $rp = $repo.Replace("'", "''")
    $lf = $logFile.Replace("'", "''")
    $wrapperText = @"
`$ErrorActionPreference = 'Stop'
try {
    & '$sc' -Destination '$rp' -Components @($componentList) *>&1 | ForEach-Object { `$_.ToString() } | Out-File -LiteralPath '$lf' -Encoding UTF8
} catch {
    (`$_ | Out-String) | Out-File -LiteralPath '$lf' -Encoding UTF8 -Append
    exit 1
}
exit 0
"@
    Set-Content -LiteralPath $wrapper -Value $wrapperText -Encoding UTF8
    $script:vodkaRuntimeInstalling = $true
    $proc = $null
    try {
        $proc = Start-HiddenPowerShell "-NoProfile -ExecutionPolicy Bypass -File `"$wrapper`"" $repo
        while ($proc -and -not $proc.HasExited) {
            # Pump the UI while the runtime installer runs so the launcher does not freeze.
            if ($proc.WaitForExit(120)) { break }
            Pump
        }
    } finally {
        $script:vodkaRuntimeInstalling = $false
        Remove-Item -LiteralPath $wrapper -Force -ErrorAction SilentlyContinue
    }
    $missing = @(Get-VodkaRuntimeMissingFiles $b)
    $exitCode = if ($proc) { $proc.ExitCode } else { '?' }
    if ($missing.Count -gt 0 -or ($proc -and $proc.ExitCode -ne 0)) {
        $detail = ''
        try {
            if (Test-Path -LiteralPath $logFile) {
                $lines = @(Get-Content -LiteralPath $logFile -ErrorAction SilentlyContinue | Where-Object { $_.Trim() })
                if ($lines.Count -gt 0) { $detail = ($lines | Select-Object -Last 4) -join ' | ' }
            }
        } catch { }
        if ($detail) { Add-Log ("VODKA runtime: " + $detail) }
        Add-LogT 'log.vodkaRuntimesFail' @($exitCode)
        $relLog = 'logs\vodka-runtimes.log'
        if ($missing.Count -gt 0) {
            Show-Notification (T 'app.title') ((T 'msg.runtimeInitFailMissing') -f $b.name, ($missing -join ', '), $relLog) 'warning' 14
        } else {
            Show-Notification (T 'app.title') ((T 'msg.runtimeInitFailLog') -f $b.name, $exitCode, $relLog) 'warning' 14
        }
        return $false
    }
    return $true
}

function Test-MiniXSRuntimeFiles($b) {
    $repo = Get-RepoPath $b
    if (-not (Test-Path -LiteralPath (Join-Path $repo 'D3D12\D3D12Core.dll'))) { return $false }
    if ((Get-DetectedGpuVendor) -eq 'nvidia') { return (Test-Path -LiteralPath (Join-Path $repo 'dlss\nvngx_dlss.dll')) }
    return (Test-Path -LiteralPath (Join-Path $repo 'fsr\amd_fidelityfx_loader_dx12.dll'))
}

function Initialize-MiniXSRuntime($b) {
    $repo = Get-RepoPath $b
    $exe = Get-ExePath $b
    if (-not (Test-Path -LiteralPath $exe)) { return $false }
    if (Test-MiniXSRuntimeFiles $b) { return $true }
    Add-LogT 'log.minixsRuntimes'
    if (-not (Test-Path -LiteralPath (Join-Path $repo 'D3D12\D3D12Core.dll'))) {
        Start-HiddenProcess $exe 'get-d3d12' $repo -Wait | Out-Null
    }
    $vendor = Get-DetectedGpuVendor
    if ($vendor -eq 'nvidia') {
        if (-not (Test-Path -LiteralPath (Join-Path $repo 'dlss'))) { Start-HiddenProcess $exe 'get-dlss' $repo -Wait | Out-Null }
    } else {
        if (-not (Test-Path -LiteralPath (Join-Path $repo 'fsr'))) { Start-HiddenProcess $exe 'get-fsr' $repo -Wait | Out-Null }
    }
    $ok = Test-MiniXSRuntimeFiles $b
    if (-not $ok) {
        Add-LogT 'log.minixsRuntimesFail'
        Show-Notification (T 'app.title') ((T 'msg.runtimeInitFail') -f $b.name) 'warning' 12
    }
    return $ok
}

function Test-BogdyRuntimeFiles($b) {
    $repo = Get-RepoPath $b
    # The AMD package ships D3D12, fsr, xess and SDL3; dlss only exists for NVIDIA builds, so requiring it on AMD
    # made every launch think the runtime was missing and reinstall the whole release.
    $required = @('D3D12\D3D12Core.dll', 'fsr\amd_fidelityfx_loader_dx12.dll', 'SDL3.dll')
    $vendor = [string]$b.gpuVendor
    if (-not $vendor) { $vendor = Get-DetectedGpuVendor }
    if ($vendor -eq 'nvidia') { $required += 'dlss\nvngx_dlss.dll' }
    foreach ($f in $required) {
        if (-not (Test-Path -LiteralPath (Join-Path $repo $f))) { return $false }
    }
    return $true
}

function Test-VictoryRuntimeFiles($b) {
    $exeDir = Split-Path -Parent (Get-ExePath $b)
    if (-not $exeDir -or -not (Test-Path -LiteralPath $exeDir)) { return $false }
    foreach ($n in @('D3D12', 'dlss', 'fsr')) {
        if (-not (Test-Path -LiteralPath (Join-Path $exeDir $n))) { return $false }
    }
    return $true
}

function Sync-VictoryRuntimeLibs($b) {
    $donor = Get-HomePath $script:cfg.builds.bogdy
    if (-not $donor -or -not (Test-Path -LiteralPath $donor)) { return }
    $exeDir = Split-Path -Parent (Get-ExePath $b)
    if (-not $exeDir) { return }
    New-Item -ItemType Directory -Force -Path $exeDir | Out-Null
    foreach ($n in @('D3D12', 'dlss', 'fsr', 'xess', 'shader-replace')) {
        $s = Join-Path $donor $n
        $t = Join-Path $exeDir $n
        if ((Test-Path -LiteralPath $s) -and -not (Test-Path -LiteralPath $t)) {
            Copy-Item -LiteralPath $s -Destination $t -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Initialize-BuildRuntime($b) {
    if (-not $b) { return $true }
    if ([string]$b.installer -eq 'vodka') {
        if (-not (Test-VodkaShaderReplace $b)) {
            Add-LogT 'log.runtimeRepair' @($b.name)
            Install-VodkaRuntime $b
        }
        if (-not (Test-VodkaShaderReplace $b)) {
            Add-LogT 'log.vodkaShadersMissing'
            Show-Notification (T 'app.title') (T 'msg.vodkaShadersMissing') 'warning' 14
            return $false
        }
        return (Initialize-VodkaRuntime $b)
    }
    if ([string]$b.installer -eq 'minixs') { return (Initialize-MiniXSRuntime $b) }
    if ($b.custom -and $b.precompiled -and $b.updateRepo) {
        if (-not (Test-CustomReleaseFiles $b)) {
            Add-LogT 'log.runtimeRepair' @($b.name)
            if (-not (Install-CustomRelease $b)) { return $false }
        }
    }
    if ($b.custom -and [string]$b.engine -eq 'vodka') {
        if (-not (Test-VodkaShaderReplace $b)) {
            Add-LogT 'log.runtimeRepair' @($b.name)
            Install-VodkaRuntime $b
        }
        if (-not (Test-VodkaShaderReplace $b)) {
            Add-LogT 'log.vodkaShadersMissing'
            Show-Notification (T 'app.title') (T 'msg.vodkaShadersMissing') 'warning' 14
            return $false
        }
        return (Initialize-VodkaRuntime $b)
    }
    $exeName = ''
    try { $exeName = [IO.Path]::GetFileNameWithoutExtension([string]$b.exe) } catch { }
    $isLarp = ($b.engine -eq 'larp' -or $b.process -eq 'larp' -or $exeName -eq 'larp')
    if ($isLarp) {
        if (Test-LarpRuntimeLibs $b) { return $true }
        Add-LogT 'log.runtimeRepair' @($b.name)
        if ($b.custom) {
            Sync-LarpRuntimeLibs $b
        } else {
            Install-LarpRuntime $b
        }
        if (Test-LarpRuntimeLibs $b) { return $true }
        if ($b.custom) {
            Prepare-Selected
            Sync-LarpRuntimeLibs $b
            if (Test-LarpRuntimeLibs $b) { return $true }
        }
        Show-Notification (T 'app.title') ((T 'msg.runtimeInitFail') -f $b.name) 'warning' 12
        return $false
    }
    if ([string]$b.installer -eq 'bogdy') {
        if (Test-BogdyRuntimeFiles $b) { return $true }
        Add-LogT 'log.runtimeRepair' @($b.name)
        Install-BogdyBuild $b
        if (Test-BogdyRuntimeFiles $b) { return $true }
        Show-Notification (T 'app.title') ((T 'msg.runtimeInitFail') -f $b.name) 'warning' 12
        return $false
    }
    if ($b.custom -and ($b.engine -in @('victory', 'darner') -or $b.process -like 'victory*' -or $b.process -eq 'darner' -or $exeName -like 'victory*' -or $exeName -eq 'darner')) {
        if (Test-VictoryRuntimeFiles $b) { return $true }
        Sync-VictoryRuntimeLibs $b
        if (Test-VictoryRuntimeFiles $b) { return $true }
        if ($b.engine -eq 'darner' -or $b.process -eq 'darner' -or $exeName -eq 'darner') {
            Show-Notification (T 'app.title') ((T 'msg.runtimeInitFail') -f $b.name) 'warning' 12
            return $true
        }
        Prepare-Selected
        Sync-VictoryRuntimeLibs $b
        if (Test-VictoryRuntimeFiles $b) { return $true }
        Show-Notification (T 'app.title') ((T 'msg.runtimeInitFail') -f $b.name) 'warning' 12
        return $false
    }
    return $true
}

function Install-MiniXS($b, [string]$tagOverride = '') {
    if (-not $b) { return }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        Add-LogT 'msg.closeForUpdate' @($b.name)
        Show-Notification (T 'app.title') ((T 'msg.closeForUpdate') -f $b.name) 'warning' 8
        return
    }
    Add-LogT 'log.downloading' @($b.name)
    Set-Bar 10; Pump
    $tmp = ''
    try {
        $rel = if ($tagOverride) { Get-ReleaseByTag $b $tagOverride } else { Get-TargetRelease $b }
        if (-not $rel) { throw 'nessuna release trovata' }
        $tag = [string]$rel.tag_name
        $asset = $rel.assets | Where-Object { $_.name -ieq 'MiniXS.exe' } | Select-Object -First 1
        if (-not $asset) { $asset = $rel.assets | Where-Object { $_.name -match '(?i)\.exe$' } | Select-Object -First 1 }
        if (-not $asset) { throw 'MiniXS.exe non trovato nella release' }
        $dest = Get-RepoPath $b
        New-Item -ItemType Directory -Force -Path $dest, (Join-Path $dest 'cache'), (Join-Path $dest 'data') | Out-Null
        $exePath = Join-Path $dest 'MiniXS.exe'
        $tmp = Join-Path $env:TEMP ('minixs-' + [guid]::NewGuid().ToString('N') + '.exe')
        Invoke-DownloadWithProgress $asset.browser_download_url $tmp $asset.name (Get-AssetSha $asset)
        Set-Bar 60; Pump
        if (Test-Path -LiteralPath $exePath) { Copy-Item -LiteralPath $exePath -Destination ($exePath + '.bak') -Force -ErrorAction SilentlyContinue }
        Move-Item -LiteralPath $tmp -Destination $exePath -Force
        $null = Initialize-MiniXSRuntime $b
        $ver = ($tag -replace '^v', '')
        $bi = Get-BuildInfoPath $b
        if ($bi) { @("version=$ver", "tag=$tag", "installed=$((Get-Date).ToString('o'))", 'exe=MiniXS.exe') | Set-Content -LiteralPath $bi -Encoding ASCII }
        Save-Config
        Set-Bar 100; Pump
        $script:buildUpdateTags.Remove($script:buildId)
        try { Update-DefaultBuildList } catch { }
        Add-LogT 'log.updated' @($b.name, $tag)
        Update-Status
        Show-Notification (T 'app.title') ((T 'msg.runtimeUpdated') -f $b.name, $tag) 'info' 8
    } catch {
        Add-Log ("$($b.name): " + $_.Exception.Message)
        Show-Notification (T 'app.title') (((T 'msg.updateFail') -f $b.name) + $_.Exception.Message) 'error' 10
        Set-Bar 0
    } finally {
        if ($tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
}

function Install-VodkaRuntime($b, [string]$tagOverride = '') {
    if (-not $b) { return }
    if ($b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled) {
        Add-LogT 'msg.updatesDisabled' @($b.name)
        Show-Notification (T 'app.title') ((T 'msg.updatesDisabled') -f $b.name) 'info' 8
        return
    }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        Add-LogT 'msg.closeForUpdate' @($b.name)
        Show-Notification (T 'app.title') ((T 'msg.closeForUpdate') -f $b.name) 'warning' 8
        return
    }
    Add-LogT 'log.downloading' @($b.name)
    Set-Bar 10; Pump
    $zip = ''; $stage = ''
    try {
        $rel = if ($tagOverride) { Get-ReleaseByTag $b $tagOverride } else { Get-TargetRelease $b }
        if (-not $rel) { throw 'nessuna release trovata' }
        $tag = [string]$rel.tag_name
        $assets = @($rel.assets)
        $shaMap = @{}
        $sumAsset = $assets | Where-Object { $_.name -match '(?i)^sha256(sum)?s?\.txt$' } | Select-Object -First 1
        if ($sumAsset) {
            try {
                $sumContent = (Invoke-WebRequest -Uri $sumAsset.browser_download_url -UseBasicParsing -TimeoutSec 20).Content
                if ($sumContent -is [byte[]]) { $sumContent = [Text.Encoding]::UTF8.GetString($sumContent) }
                foreach ($ln in ([string]$sumContent -split "`r?`n")) {
                    if ($ln -match '^\s*([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$') {
                        $shaMap[$Matches[2].Trim().ToLowerInvariant()] = $Matches[1].ToLowerInvariant()
                    }
                }
            } catch { }
        }
        $asset = Select-VodkaReleaseAsset $b $assets
        if (-not $asset) { throw 'ZIP VODKA non trovato nella release' }
        $assetSha = Get-AssetSha $asset
        if (-not $assetSha -and $shaMap.ContainsKey(([string]$asset.name).ToLowerInvariant())) { $assetSha = $shaMap[([string]$asset.name).ToLowerInvariant()] }
        if (-not $assetSha) {
            # Some forges (GTA Hub/Codefloe 1.1.2) do not expose asset digests in the API; try SHA256SUMS.txt beside the ZIP.
            try {
                if ([string]$asset.browser_download_url -match '^(https?://[^/]+/[^/]+/[^/]+/releases/download/[^/]+)/') {
                    $sumContent = (Invoke-WebRequest -Uri "$($Matches[1])/SHA256SUMS.txt" -UseBasicParsing -TimeoutSec 15).Content
                    if ($sumContent -is [byte[]]) { $sumContent = [Text.Encoding]::UTF8.GetString($sumContent) }
                    foreach ($ln in ([string]$sumContent -split "`r?`n")) {
                        if ($ln -match '^\s*([0-9A-Fa-f]{64})\s+\*?(.+?)\s*$') { $shaMap[$Matches[2].Trim().ToLowerInvariant()] = $Matches[1].ToLowerInvariant() }
                    }
                    if ($shaMap.ContainsKey(([string]$asset.name).ToLowerInvariant())) { $assetSha = $shaMap[([string]$asset.name).ToLowerInvariant()] }
                }
            } catch { }
        }
        $zip = Join-Path $env:TEMP ('vodka-' + [guid]::NewGuid().ToString('N') + '.zip')
        $stage = Join-Path $env:TEMP ('vodka-' + [guid]::NewGuid().ToString('N'))
        Invoke-DownloadWithProgress $asset.browser_download_url $zip $asset.name $assetSha
        Set-Bar 55; Pump
        Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force
        $wantedExe = ''
        if ([string]$b.exe) { try { $wantedExe = [IO.Path]::GetFileName([string]$b.exe) } catch { } }
        $hasExe = {
            param([string]$dir)
            if (-not $dir) { return $false }
            if ($wantedExe -and (Test-Path -LiteralPath (Join-Path $dir $wantedExe))) { return $true }
            if (Test-Path -LiteralPath (Join-Path $dir 'vodka-continued.exe')) { return $true }
            if (Test-Path -LiteralPath (Join-Path $dir 'vodka.exe')) { return $true }
            return $false
        }
        $srcRoot = $stage
        if (-not (& $hasExe $srcRoot)) {
            $sub = Get-ChildItem -LiteralPath $stage -Directory -ErrorAction SilentlyContinue | Where-Object { & $hasExe $_.FullName } | Select-Object -First 1
            if ($sub) { $srcRoot = $sub.FullName }
        }
        $exeName = ''
        if ($wantedExe -and (Test-Path -LiteralPath (Join-Path $srcRoot $wantedExe))) { $exeName = $wantedExe }
        elseif (Test-Path -LiteralPath (Join-Path $srcRoot 'vodka-continued.exe')) { $exeName = 'vodka-continued.exe' }
        elseif (Test-Path -LiteralPath (Join-Path $srcRoot 'vodka.exe')) { $exeName = 'vodka.exe' }
        else {
            $exeHit = Get-ChildItem -LiteralPath $srcRoot -File -Filter 'vodka*.exe' -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -notmatch '(?i)launcher|unins|setup|install|crash|update' } | Sort-Object Length -Descending | Select-Object -First 1
            if ($exeHit) { $exeName = $exeHit.Name }
        }
        if (-not $exeName) { throw 'eseguibile VODKA non trovato nello zip' }
        $dest = Get-RepoPath $b
        New-Item -ItemType Directory -Force -Path $dest, (Join-Path $dest 'cache'), (Join-Path $dest 'data') | Out-Null
        $preserve = @('data', 'cache', 'logs', 'backups', 'settings.ini', 'bindings.ini', 'options.ini', 'user.ps1', 'user.env', 'game-dir.txt', 'vodka-portable.txt',
            'mods', 'mods_disabled_external', 'D3D12', 'dlss', 'fsr', 'xess', 'streamline', 'mfg', 'ultrawide',
            'vise_core.dll', 'xinput1_4.dll', 'vise.ini', 'vise-bundle.json', 'ViceHook.dll', 'ViceHook.ini',
            'ViceHook.dll.spectre-disabled', 'ViceHook.ini.spectre-disabled', '.vise-install-manifest.json', '.vise-manage-manifest.json', 'plugins', 'profiles')
        Get-ChildItem -LiteralPath $srcRoot -Force | ForEach-Object {
            if ($preserve -contains $_.Name) { return }
            $target = Join-Path $dest $_.Name
            if ($_.PSIsContainer) {
                if ($_.Name -eq 'shader-replace' -or $_.Name -eq 'scripts') {
                    # Aggiunge/aggiorna i file upstream senza cancellare script utente (es. spectre_menu.luau).
                    New-Item -ItemType Directory -Force -Path $target | Out-Null
                    Copy-Item -Path (Join-Path $_.FullName '*') -Destination $target -Recurse -Force
                    return
                }
                if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue }
                Copy-Item -LiteralPath $_.FullName -Destination $target -Recurse -Force
            } else {
                Copy-Item -LiteralPath $_.FullName -Destination $target -Force
            }
        }
        $relExe = $exeName
        if ([string]$b.exe -ne $relExe) { $b.exe = $relExe }
        $procName = [IO.Path]::GetFileNameWithoutExtension($exeName)
        if ([string]$b.process -ne $procName) { $b.process = $procName }
        $runScript = Join-Path $dest 'scripts\get-runtimes.ps1'
        $rtOk = $true
        if (Test-Path -LiteralPath $runScript) {
            $rtOk = Initialize-VodkaRuntime $b -Force
        }
        $ver = ($tag -replace '^[vV](?=\d)', '')
        $bi = Get-BuildInfoPath $b
        if ($bi) {
            $biLines = @("version=$ver", "tag=$tag", "installed=$((Get-Date).ToString('o'))", "exe=$relExe")
            try { $biLines += ("exe_sha256=" + (Get-FileHash -LiteralPath (Join-Path $dest $relExe) -Algorithm SHA256).Hash) } catch { }
            Set-Content -LiteralPath $bi -Value $biLines -Encoding ASCII
        }
        Save-Config
        Set-Bar 100; Pump
        $script:buildUpdateTags.Remove($script:buildId)
        try { Update-DefaultBuildList } catch { }
        Update-Status
        if ($rtOk) {
            Add-LogT 'log.updated' @($b.name, $tag)
            Show-Notification (T 'app.title') ((T 'msg.runtimeUpdated') -f $b.name, $tag) 'info' 8
        }
    } catch {
        Add-Log ("$($b.name): " + $_.Exception.Message)
        Show-Notification (T 'app.title') (((T 'msg.updateFail') -f $b.name) + $_.Exception.Message) 'error' 10
        Set-Bar 0
    } finally {
        if ($zip) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
        if ($stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Prepare-Selected {
    $b = Get-Build
    if (-not $b) { return }
    if ($b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled) {
        Add-LogT 'msg.updatesDisabled' @($b.name)
        Show-Notification (T 'app.title') ((T 'msg.updatesDisabled') -f $b.name) 'info' 8
        return
    }
    if ($b.precompiled) {
        if ([string]$b.installer -eq 'larpamd' -or $script:buildId -eq 'larp') { Install-LarpRuntime $b }
        elseif ([string]$b.installer -eq 'larpcity') { Install-LarpRuntime $b }
        elseif ([string]$b.installer -eq 'bogdy') { Install-BogdyBuild $b }
        elseif ([string]$b.installer -eq 'minixs') { Install-MiniXS $b }
        elseif ([string]$b.installer -eq 'vodka') { Install-VodkaRuntime $b }
        elseif ($b.custom) { $null = Install-CustomRelease $b }
        else { Add-LogT 'msg.precompiled' }
        return
    }
    if ($b.custom) {
        if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Add-LogT 'msg.closeGameFirst'; return }
        $repo = Get-RepoPath $b
        $pinned = [string]$b.version
        $rel = $null
        if (-not $pinned) { try { $rel = Get-LatestRelease $b } catch { } }
        $channel = if ([string]$b.channel -eq 'pre') { 'pre' } else { 'stable' }
        $tag = if ($pinned) { $pinned } elseif ($channel -eq 'pre' -and $rel) { [string]$rel.tag_name } else { '' }
        if ($git -and (Test-Path -LiteralPath (Join-Path $repo '.git'))) {
            try {
                & $git -C $repo fetch --tags --prune origin 2>&1 | Out-Null
                if ($tag) {
                    & $git -C $repo checkout --force $tag 2>&1 | Out-Null
                    if ($LASTEXITCODE -eq 0) { Add-LogT 'log.customTagUpdated' @($tag) }
                    else { Add-LogT 'log.checkoutFailedBranch' @($tag); & $git -C $repo pull --ff-only 2>&1 | Out-Null }
                } else {
                    & $git -C $repo remote set-head origin -a 2>&1 | Out-Null
                    $def = "$(& $git -C $repo symbolic-ref --short refs/remotes/origin/HEAD 2>$null)".Trim()
                    if ($def -like 'origin/*') { & $git -C $repo checkout --force ($def.Substring(7)) 2>&1 | Out-Null }
                    else { & $git -C $repo checkout --force main 2>&1 | Out-Null }
                    & $git -C $repo pull --ff-only 2>&1 | Out-Null
                    Add-LogT 'log.customBranchUpdated'
                }
            } catch { Add-Log ('git update: ' + $_.Exception.Message) }
        } elseif ($b.repoUrl) {
            Add-LogT 'msg.customZipUpdate'
            try {
                $rt = Join-Path $repo '.runtime'
                $rtBak = "$rt.bak"
                if (Test-Path -LiteralPath $rt) {
                    if (Test-Path -LiteralPath $rtBak) { Remove-Item -LiteralPath $rtBak -Recurse -Force -ErrorAction SilentlyContinue }
                    Move-Item -LiteralPath $rt -Destination $rtBak -Force
                }
                if (Test-Path -LiteralPath $repo) { Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue }
                if ($tag) { Expand-RepoArchive ([string]$b.repoUrl) $repo ("refs/tags/" + $tag) } else { Expand-RepoArchive ([string]$b.repoUrl) $repo }
                if (Test-Path -LiteralPath $rtBak) {
                    if (Test-Path -LiteralPath $rt) { Remove-Item -LiteralPath $rt -Recurse -Force -ErrorAction SilentlyContinue }
                    Move-Item -LiteralPath $rtBak -Destination $rt -Force
                }
                $tagText = if ($tag) { " $tag" } else { '' }
                Add-LogT 'log.customZipUpdated' @($tagText)
            } catch { Add-LogT 'log.customCloneFail' @($_.Exception.Message) }
        }
        if ($tag) {
            $bi = Get-BuildInfoPath $b
            if ($bi) {
                $keep = @()
                if (Test-Path -LiteralPath $bi) { $keep = @(Get-Content -LiteralPath $bi -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch '^(tag|commit|built|updated)=' }) }
                @($keep + "tag=$tag" + "updated=$((Get-Date).ToString('o'))") | Set-Content -LiteralPath $bi -Encoding ASCII
            }
        }
        Compile-Selected
        return
    }
    if ($b.launchMode -eq 'script') {
        if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Add-LogT 'msg.closeGameFirst'; return }
        $ans = Show-Confirm (T 'app.title') ((T 'confirm.prepare') -f $b.name)
        if ($ans -ne 'Yes') { return }
        $script:updateStatusPath = Join-Path (Get-HomePath $b) 'update-status.txt'
        if (Test-Path -LiteralPath $script:updateStatusPath) { Remove-Item -LiteralPath $script:updateStatusPath -Force -ErrorAction SilentlyContinue }
        $script:lastUpdateMsg = ''
        $script:updateRunning = $true
        $tagArg = ''
        if ([string]$b.version) { $tagArg = ' -Tag "' + ([string]$b.version).Replace('"', '') + '"' }
        $script:updateProc = Start-HiddenPowerShell "-NoProfile -ExecutionPolicy Bypass -File `"$root\UPDATE-SOURCE.ps1`" -ProgressFile `"$script:updateStatusPath`" -NoPause$tagArg"
        $script:updateTimer.Start()
        Add-LogT 'log.prepareStarted'
    } else {
        if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Add-LogT 'msg.closeGameFirst'; return }
        Add-LogT 'log.larpSourceUpdate'
        $repo = Get-RepoPath $b
        if ($git) {
            try {
                & $git -C $repo fetch origin 2>&1 | Out-Null
                & $git -C $repo checkout -B larp-latest origin/main 2>&1 | Out-Null
            } catch { Add-Log ('git: ' + $_.Exception.Message) }
        } else { Add-LogT 'log.larpNoGit' }
        Compile-Selected
    }
}

function Apply-Defender {
    Add-LogT 'log.defenderRequest'
    $tmp = Join-Path $env:TEMP 'spectre-defender.ps1'
    $result = Join-Path $env:TEMP 'spectre-defender-result.txt'
    if (Test-Path -LiteralPath $result) { Remove-Item -LiteralPath $result -Force -ErrorAction SilentlyContinue }
    $b = Get-Build
    $paths = @($script:cfg.gameDir, (Join-Path $root 'run-revictory'), (Join-Path $root 'run-larp'), (Get-RepoPath $b))
    $exe = Get-ExePath $b
    $proc = $b.process
    $pathLines = ($paths | ForEach-Object { "  '" + ($_ -replace "'", "''") + "'" }) -join ",`n"
    $content = @'
$ErrorActionPreference = 'Continue'
$paths = @(
__PATHS__
)
$log = @()
foreach ($p in $paths) { try { Add-MpPreference -ExclusionPath $p -ErrorAction Stop; $log += "OK path: $p" } catch { $log += "ERR path: $p -> $($_.Exception.Message)" } }
try { Add-MpPreference -ExclusionProcess '__PROC__' -ErrorAction Stop; $log += 'OK process: __PROC__' } catch { $log += "ERR process: $($_.Exception.Message)" }
$log | Out-File -FilePath '__RESULT__' -Encoding utf8
'@
    $content = $content.Replace('__PATHS__', $pathLines).Replace('__PROC__', ($proc + '.exe')).Replace('__RESULT__', $result)
    Set-Content -LiteralPath $tmp -Value $content -Encoding UTF8
    try {
        Start-Process powershell -Verb RunAs -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tmp`""
        if (Test-Path -LiteralPath $result) { foreach ($l in Get-Content -LiteralPath $result) { Add-Log $l } }
    } catch { Add-LogT 'log.defenderOff' @($_.Exception.Message) }
}

function Close-SelectedGame {
    $b = Get-Build
    $p = Get-Process -Name $b.process -ErrorAction SilentlyContinue
    if (-not $p) { Add-LogT 'msg.gameClosed'; return }
    if ($b.launchMode -eq 'script' -and $b.closeScript) {
        $s = Join-Path $root $b.closeScript
        if (Test-Path -LiteralPath $s) { Start-HiddenPowerShell "-NoProfile -ExecutionPolicy Bypass -File `"$s`"" | Out-Null; return }
    }
    # LARP writes its pipeline cache while closing: never force-kill it.
    foreach ($x in $p) { try { $x.CloseMainWindow() | Out-Null } catch { } }
    Start-Sleep -Seconds 3
    $still = Get-Process -Name $b.process -ErrorAction SilentlyContinue
    if ($still) {
        Add-LogT 'msg.larpClose'
        Show-Notification (T 'app.title') ((T 'msg.larpClose')) 'info' 5
    }
}

function Open-Backups {
    $b = Get-Build
    $homePath = Get-HomePath $b
    if (-not $homePath) { return }
    $bk = Join-Path $homePath 'backups'
    if (-not (Test-Path -LiteralPath $bk)) { New-Item -ItemType Directory -Force -Path $bk | Out-Null }
    Start-Process explorer.exe $bk
}
function Open-BuildFolder { Start-Process explorer.exe (Get-RepoPath (Get-Build)) }
function Open-LauncherFolder { Start-Process explorer.exe $root }
function Open-LogsFolder {
    $b = Get-Build
    $logs = Join-Path (Get-HomePath $b) 'logs'
    if (-not (Test-Path -LiteralPath $logs)) { $logs = Get-RepoPath $b }
    if (Test-Path -LiteralPath $logs) { Start-Process explorer.exe $logs }
    else { Show-Notification (T 'app.title') (T 'saves.noSaves') 'warning' 6 }
}
function Export-Diagnostics {
    $b = Get-Build
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $stage = Join-Path $env:TEMP ('spectre-diag-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    try {
        $cfgCopy = Join-Path $stage 'launcher-config.json'
        Copy-Item -LiteralPath $configPath -Destination $cfgCopy -Force -ErrorAction SilentlyContinue
        $bi = Get-BuildInfoPath $b
        if ($bi -and (Test-Path -LiteralPath $bi)) { Copy-Item -LiteralPath $bi -Destination (Join-Path $stage (Split-Path -Leaf $bi)) -Force }
        $homePath = Get-HomePath $b
        if ($homePath -and (Test-Path -LiteralPath (Join-Path $homePath 'logs'))) {
            Copy-Item -Path (Join-Path $homePath 'logs\*') -Destination $stage -Recurse -Force -ErrorAction SilentlyContinue
        }
        $data = Get-SavesDataDir $b
        if ($data -and (Test-Path -LiteralPath $data)) {
            Get-ChildItem -LiteralPath $data -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object {
                foreach ($n in @('crashes.log', 'settings.ini')) {
                    $p = Join-Path $_.FullName $n
                    if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination (Join-Path $stage ($_.Name + '-' + $n)) -Force -ErrorAction SilentlyContinue }
                }
            }
        }
        $gpu = ''
        try {
            $gpu = (Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Select-Object -First 1).Name
        } catch { }
        $lines = @(
            "Spectre Launcher VI diagnostics",
            "date=$((Get-Date).ToString('o'))",
            "launcher=$($script:cfg.launcherVersion)",
            "build=$($b.name)",
            "repo=$(Get-RepoPath $b)",
            "exe=$(Get-ExePath $b)",
            "runtime=$(Get-RuntimePath $b)",
            "gpu=$gpu",
            "gameDir=$($script:cfg.gameDir)",
            "bcpack=$($script:cfg.bcpackPath)",
            "os=$([Environment]::OSVersion.VersionString)"
        )
        Set-Content -LiteralPath (Join-Path $stage 'diagnostics.txt') -Value $lines -Encoding UTF8
        $outDir = Join-Path $root 'backup'
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
        $zip = Join-Path $outDir ('diagnostics-' + $stamp + '.zip')
        if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
        Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -Force
        Add-LogT 'launcher.diagnosticsDone' @($zip)
        Show-Notification (T 'app.title') ((T 'launcher.diagnosticsDone') -f $zip) 'success' 10
    } catch {
        Show-Notification (T 'app.title') ((T 'launcher.diagnosticsDesc') + ' ' + $_.Exception.Message) 'error' 10
    } finally {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Install-LarpRuntime($b = $null, [string]$tagOverride = '', [string]$assetFilterOverride = '', [string]$gpuVendorOverride = '') {
    if (-not $b) { $b = $script:cfg.builds.larp }
    if (-not $b) { Add-LogT 'log.noBuildLarp'; return }
    $probe = $b
    if ($assetFilterOverride) {
        try { $probe = $b.PSObject.Copy(); $probe.assetFilter = $assetFilterOverride } catch { $probe = $b }
    }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        Add-LogT 'msg.closeForRuntime' @($b.name)
        Show-Notification (T 'app.title') ((T 'msg.closeForRuntime') -f $b.name) 'warning' 8
        return
    }
    Add-LogT 'log.downloadRuntime' @($b.name)
    Set-Bar 10; Pump
    $tmp = ''
    $stage = ''
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rel = if ($tagOverride) { Get-ReleaseByTag $b $tagOverride } else { Get-TargetRelease $probe }
        if (-not $rel) { throw 'nessuna release trovata' }
        $tag = [string]$rel.tag_name
        $assets = @($rel.assets | Where-Object { $_.name -match '\.zip$' -and $_.name -notmatch 'linux|proton' })
        if ($probe.assetFilter) { $assets = @($assets | Where-Object { Test-ReleaseAssetName $_.name $probe }) }
        $asset = $assets | Sort-Object @{Expression={ if ($_.name -match 'FULL') { 0 } else { 1 } }}, @{Expression={ -$_.size }} | Select-Object -First 1
        if (-not $asset) { throw 'nessun asset zip adatto nella release' }
        $tmp = Join-Path $env:TEMP ('larp-runtime-' + [guid]::NewGuid().ToString('N') + '.zip')
        Invoke-DownloadWithProgress $asset.browser_download_url $tmp $asset.name (Get-AssetSha $asset)
        Set-Bar 55; Pump
        $stage = Join-Path $env:TEMP ('larp-runtime-' + [guid]::NewGuid().ToString('N'))
        Expand-Archive -LiteralPath $tmp -DestinationPath $stage -Force
        $srcRoot = $stage
        $isRuntimeRoot = {
            param($dir)
            (Test-Path -LiteralPath (Join-Path $dir 'series-s.cmd')) -or (Test-Path -LiteralPath (Join-Path $dir 'bin\larp.exe'))
        }
        if (-not (& $isRuntimeRoot $srcRoot)) {
            $sub = Get-ChildItem -LiteralPath $stage -Directory -ErrorAction SilentlyContinue | Where-Object { & $isRuntimeRoot $_.FullName } | Select-Object -First 1
            if ($sub) { $srcRoot = $sub.FullName }
        }
        if (-not (& $isRuntimeRoot $srcRoot)) { throw 'runtime LARP non trovato nello zip (series-s.cmd / bin\larp.exe)' }

        $dest = if ($b.runtime) { Join-Path $root $b.runtime } else { Join-Path $root ('run-' + $script:buildId) }
        New-Item -ItemType Directory -Force -Path $dest | Out-Null

        # Backup leggero dei file utente (niente cache) prima dell'update.
        $oldTag = Get-BuildInfoTag $b
        if (-not $oldTag) { $oldTag = Get-BuildVersion $b }
        $bk = Join-Path $root ('backup\' + $script:buildId + '-' + (($oldTag -replace '[^A-Za-z0-9._-]', '-')) + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
        New-Item -ItemType Directory -Force -Path $bk | Out-Null
        foreach ($f in @('options.ini', 'bindings.ini', 'game-dir.txt', 'BUILD.txt', 'user.ps1', 'user.env')) {
            $p = Join-Path $dest $f
            if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination (Join-Path $bk $f) -Force -ErrorAction SilentlyContinue }
        }
        $lpOld = Join-Path $dest 'bin\launch.ps1'
        if (Test-Path -LiteralPath $lpOld) { Copy-Item -LiteralPath $lpOld -Destination (Join-Path $bk 'launch.ps1') -Force -ErrorAction SilentlyContinue }

        # Copia i file nuovi preservando dati, cache, log, backup e configurazioni utente.
        $preserve = @('data', 'cache', 'logs', 'backups', 'game-dir.txt', 'options.ini', 'bindings.ini', 'user.ps1', 'user.env')
        $keepLaunch = [bool]$b.preserveLaunch
        $binDest = Join-Path $dest 'bin'
        Get-ChildItem -LiteralPath $srcRoot -Force | ForEach-Object {
            if ($preserve -contains $_.Name) { return }
            if ($_.Name -ieq 'bin') {
                New-Item -ItemType Directory -Force -Path $binDest | Out-Null
                $binHasVise = Test-Path -LiteralPath (Join-Path $binDest 'vise_core.dll')
                $viseKeep = @('xinput1_4.dll', 'vise_core.dll', 'vise.ini', 'vise-bundle.json', 'ViceHook.dll', 'ViceHook.ini', 'ViceHook.dll.spectre-disabled', 'ViceHook.ini.spectre-disabled', 'plugins', 'profiles', 'scripts', '.vise-manage-manifest.json', '.vise-install-manifest.json', 'vise.log', 'mods_disabled_external')
                Get-ChildItem -LiteralPath $_.FullName -Force | ForEach-Object {
                    if ($keepLaunch -and $_.Name -ieq 'launch.ps1') { return }
                    if ($binHasVise -and ($viseKeep -contains $_.Name)) { return }
                    $target = Join-Path $binDest $_.Name
                    if ($_.PSIsContainer) {
                        if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue }
                        Copy-Item -LiteralPath $_.FullName -Destination $target -Recurse -Force
                    } else {
                        Copy-Item -LiteralPath $_.FullName -Destination $target -Force
                    }
                }
            } else {
                $target = Join-Path $dest $_.Name
                if ($_.PSIsContainer) {
                    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue }
                    Copy-Item -LiteralPath $_.FullName -Destination $target -Recurse -Force
                } else {
                    Copy-Item -LiteralPath $_.FullName -Destination $target -Force
                }
            }
        }

        $rt = $dest
        if (-not (& $isRuntimeRoot $rt)) {
            $sub = Get-ChildItem -LiteralPath $dest -Directory -ErrorAction SilentlyContinue | Where-Object { & $isRuntimeRoot $_.FullName } | Select-Object -First 1
            if ($sub) { $rt = $sub.FullName }
        }
        $b.runtime = $rt.Replace($root + '\', '')
        if ($assetFilterOverride) { $b.assetFilter = $assetFilterOverride }
        if ($gpuVendorOverride) { $b.gpuVendor = $gpuVendorOverride }
        if ([string]$b.installer -eq 'larpcity') { try { Set-LarpCityDisplayPatch $b } catch { } }
        $gd = Join-Path $rt 'game-dir.txt'
        if (-not (Test-Path -LiteralPath $gd)) { Set-Content -LiteralPath $gd -Value $script:cfg.gameDir -Encoding ASCII }

        $exe = Join-Path $rt 'bin\larp.exe'
        $sha = if (Test-Path -LiteralPath $exe) { (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash } else { '' }
        $ver = ($tag -replace '^v', '' -replace '-amd.*$', '')
        $bi = Get-BuildInfoPath $b
        $lines = @("version=$ver", "tag=$tag", "installed=$((Get-Date).ToString('o'))")
        if ($sha) { $lines += "exe_sha256=$sha" }
        $lines += 'note=settings preserved'
        Set-Content -LiteralPath $bi -Value $lines -Encoding ASCII
        Save-Config
        Set-Bar 100; Pump
        $script:buildUpdateTags.Remove($script:buildId)
        try { Update-DefaultBuildList } catch { }
        Add-LogT 'log.runtimeUpdatedFull' @($b.name, $tag, $rt)
        Add-LogT 'log.backupConfig' @($bk)
        Update-Status
        Show-Notification (T 'app.title') ((T 'msg.runtimeUpdated') -f $b.name, $tag) 'info' 8
    } catch {
        Add-Log ("Runtime $($b.name): " + $_.Exception.Message)
        Show-Notification (T 'app.title') (((T 'msg.updateFail') -f $b.name) + $_.Exception.Message) 'error' 10
        Set-Bar 0
    } finally {
        if ($tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        if ($stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Patch-Paging {
    $script = Join-Path $root 'PATCH-PAGEFILE.ps1'
    if (-not (Test-Path -LiteralPath $script)) { Add-LogT 'log.pagefileScriptMissing'; return }
    Add-LogT 'log.pagingAdmin'
    try {
        Start-Process powershell -Verb RunAs -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$script`""
        Add-LogT 'msg.pagingApplied'
        Show-Notification (T 'app.title') ((T 'msg.pagingApplied')) 'info' 5
        Update-Status
    } catch { Add-Log ('Paging: ' + $_.Exception.Message) }
}

function Test-NewerVersion([string]$new, [string]$current) {
    try { return ([version]$new -gt [version]$current) } catch { return ($new -and $new -ne $current) }
}

function Get-LauncherUpdateInfo {
    $url = [string]$script:cfg.launcherUpdateUrl
    if (-not $url) { return [pscustomobject]@{ Version = ''; Url = ''; Sha256 = ''; Error = (T 'msg.launcherNoUrl') } }
    try {
        $fetchUrl = $url
        if ($url -match '^https://raw\.githubusercontent\.com/([^/]+)/([^/]+)/([^/]+)/(.+)$') {
            $owner = $Matches[1]; $repoName = $Matches[2]; $branch = $Matches[3]; $path = $Matches[4]
            try {
                $commitInfo = Invoke-RestMethod -Uri "https://api.github.com/repos/$owner/$repoName/commits/$branch" -Headers @{ 'User-Agent'='Spectre-Launcher-VI'; 'Accept'='application/vnd.github+json' } -TimeoutSec 10
                if ($commitInfo.sha) { $fetchUrl = "https://raw.githubusercontent.com/$owner/$repoName/$($commitInfo.sha)/$path" }
            } catch { }
        }
        $sep = if ($fetchUrl.Contains('?')) { '&' } else { '?' }
        $fetchUrl = $fetchUrl + $sep + 'cb=' + [guid]::NewGuid().ToString('N')
        $resp = Invoke-RestMethod -Uri $fetchUrl -Headers @{ 'User-Agent'='Spectre-Launcher-VI'; 'Cache-Control'='no-cache'; 'Pragma'='no-cache' } -TimeoutSec 15
        if ($resp -is [string]) { $m = $resp.TrimStart([char]0xFEFF) | ConvertFrom-Json } else { $m = $resp }
        return [pscustomobject]@{ Version = [string]$m.version; Url = [string]$m.url; Sha256 = [string]$m.sha256; Error = '' }
    } catch {
        return [pscustomobject]@{ Version = ''; Url = ''; Sha256 = ''; Error = $_.Exception.Message }
    }
}

function Start-LauncherUpdate($info) {
    if (-not $info -or -not $info.Url) {
        Show-Notification (T 'launcher.title') (T 'launcher.updateFail') 'error' 10
        return
    }
    Add-LogT 'launcher.downloading' @($info.Version)
    Show-Notification (T 'launcher.title') ((T 'launcher.downloading') -f $info.Version) 'info' 30
    try {
        $zip = Join-Path $env:TEMP 'spectre-launcher-update.zip'
        Invoke-DownloadWithProgress $info.Url $zip ("Launcher " + [string]$info.Version) ([string]$info.Sha256)
        if ($info.Sha256) {
            $h = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
            if ($h -ne [string]$info.Sha256) { throw 'sha256 non corrisponde' }
        }
        $tmp = Join-Path $env:TEMP ('spectre-launcher-' + [guid]::NewGuid().ToString('N'))
        Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
        $stage = Join-Path $env:TEMP ('spectre-update-stage-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $stage | Out-Null
        Copy-Item -Path (Join-Path $tmp '*') -Destination $stage -Recurse -Force
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
        $updater = Join-Path $root 'APPLY-UPDATE.ps1'
        if (-not (Test-Path -LiteralPath $updater)) {
            try { Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/SpectreHertz/SpectreLauncherVI/main/APPLY-UPDATE.ps1' -OutFile $updater -UseBasicParsing -TimeoutSec 30 } catch { }
        }
        if (-not (Test-Path -LiteralPath $updater)) { throw 'APPLY-UPDATE.ps1 non disponibile' }
        Add-LogT 'launcher.ready'
        Show-Notification (T 'launcher.title') (T 'launcher.ready') 'success' 4
        Start-HiddenPowerShell "-NoProfile -ExecutionPolicy Bypass -File `"$updater`" -Root `"$root`" -Stage `"$stage`" -Version `"$($info.Version)`" -WaitPid $PID" | Out-Null
        Start-Sleep -Milliseconds 600
        $win.Close()
    } catch {
        Add-LogT 'log.launcherUpdateFail' @($_.Exception.Message)
        Show-Notification (T 'launcher.title') ((T 'launcher.updateFail') + $_.Exception.Message) 'error' 12
    }
}

function Save-LauncherZip {
    $info = Get-LauncherUpdateInfo
    if ($info.Error -or -not $info.Url) {
        Show-Notification (T 'launcher.title') ((T 'launcher.updateFail') + [string]$info.Error) 'error' 10
        return
    }
    $dir = Join-Path $env:USERPROFILE 'Downloads'
    if (-not (Test-Path -LiteralPath $dir)) { $dir = [Environment]::GetFolderPath('Desktop') }
    $out = Join-Path $dir ("SpectreLauncherVI-" + [string]$info.Version + ".zip")
    try {
        Invoke-DownloadWithProgress $info.Url $out ("Launcher " + [string]$info.Version) ([string]$info.Sha256)
        Start-Process explorer.exe ("/select,`"" + $out + "`"")
        Show-Notification (T 'launcher.title') ((T 'launcher.manualUpdateDone') -f $out) 'success' 10
    } catch {
        Show-Notification (T 'launcher.title') ((T 'launcher.updateFail') + $_.Exception.Message) 'error' 10
    }
}

function Check-LauncherUpdate {
    $info = Get-LauncherUpdateInfo
    if ($info.Error) {
        Add-LogT 'log.launcherUpdateFail' @($info.Error)
        Show-Notification (T 'launcher.title') ((T 'launcher.updateFail') + $info.Error) 'error' 10
        return
    }
    $new = [string]$info.Version
    if ($new -and (Test-NewerVersion $new ([string]$script:cfg.launcherVersion))) {
        Add-LogT 'log.launcherAvailable' @($new)
        $script:pendingLauncherUpdate = $info
        $script:launcherNotifiedVersion = $new
        Show-Notification (T 'launcher.title') ((T 'launcher.available') -f $new, $script:cfg.launcherVersion) 'info' 20 (T 'launcher.updateNow') { Start-LauncherUpdate $script:pendingLauncherUpdate }
    } else {
        Add-LogT 'msg.launcherUpToDate'
        Show-Notification (T 'launcher.title') (T 'msg.launcherUpToDate') 'success' 4
    }
}

function Start-AutoUpdateCheck {
    if ($script:autoUpdateJob) { return }
    $url = [string]$script:cfg.launcherUpdateUrl
    if (-not $url) { return }
    try {
        $script:autoUpdateJob = Start-Job -ScriptBlock {
            param($u)
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                $h = @{ 'User-Agent'='Spectre-Launcher-VI'; 'Accept'='application/vnd.github+json' }
                $fetchUrl = $u
                if ($u -match '^https://raw\.githubusercontent\.com/([^/]+)/([^/]+)/([^/]+)/(.+)$') {
                    $owner = $Matches[1]; $repoName = $Matches[2]; $branch = $Matches[3]; $path = $Matches[4]
                    try {
                        $ci = Invoke-RestMethod -Uri "https://api.github.com/repos/$owner/$repoName/commits/$branch" -Headers $h -TimeoutSec 10
                        if ($ci.sha) { $fetchUrl = "https://raw.githubusercontent.com/$owner/$repoName/$($ci.sha)/$path" }
                    } catch { }
                }
                $sep = if ($fetchUrl.Contains('?')) { '&' } else { '?' }
                $fetchUrl = $fetchUrl + $sep + 'cb=' + [guid]::NewGuid().ToString('N')
                $r = Invoke-RestMethod -Uri $fetchUrl -Headers @{ 'User-Agent'='Spectre-Launcher-VI'; 'Cache-Control'='no-cache'; 'Pragma'='no-cache' } -TimeoutSec 15
                if ($r -is [string]) { $r = $r.TrimStart([char]0xFEFF) | ConvertFrom-Json }
                [pscustomobject]@{ Version = [string]$r.version; Url = [string]$r.url; Sha256 = [string]$r.sha256; Error = '' }
            } catch {
                [pscustomobject]@{ Version = ''; Url = ''; Sha256 = ''; Error = $_.Exception.Message }
            }
        } -ArgumentList $url
    } catch {
        Add-Log ('Auto update: ' + $_.Exception.Message)
        return
    }
    $script:lastAutoUpdateCheck = Get-Date
    $script:autoUpdateTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:autoUpdateTimer.Interval = [TimeSpan]::FromSeconds(1)
    $script:autoUpdateTimer.Add_Tick({
        $script:lastTimer = 'autoUpdate'
        if (-not $script:autoUpdateJob) { $script:autoUpdateTimer.Stop(); return }
        if ($script:autoUpdateJob.State -notin @('Completed', 'Failed')) { return }
        $res = $null
        try { $res = @($script:autoUpdateJob | Receive-Job -ErrorAction SilentlyContinue) | Select-Object -First 1 } catch { }
        Remove-Job $script:autoUpdateJob -Force -ErrorAction SilentlyContinue
        $script:autoUpdateJob = $null
        $script:autoUpdateTimer.Stop()
        if (-not $res -or $res.Error) {
            if ($res -and $res.Error) { Add-Log ('Auto update: ' + $res.Error) }
            return
        }
        if ($res.Version -and (Test-NewerVersion $res.Version ([string]$script:cfg.launcherVersion))) {
            Add-LogT 'log.launcherAvailable' @($res.Version)
            $script:pendingLauncherUpdate = $res
            if ($script:launcherNotifiedVersion -ne $res.Version) {
                $script:launcherNotifiedVersion = $res.Version
                Show-Notification (T 'launcher.title') ((T 'launcher.available') -f $res.Version, $script:cfg.launcherVersion) 'info' 20 (T 'launcher.updateNow') { Start-LauncherUpdate $script:pendingLauncherUpdate }
            }
        }
    })
    $script:autoUpdateTimer.Start()
}

function Start-AutoBuildUpdateCheck {
    if ($script:autoBuildJob) { return }
    $b = Get-Build
    if (-not $b -or -not $b.precompiled -or -not $b.repo) { return }
    if ($b.PSObject.Properties['updatesDisabled'] -and $b.updatesDisabled) { return }
    if (-not $b.updateRepo) { return }
    if (-not (Test-Path -LiteralPath (Get-ExePath $b))) { return }
    if ([string]$b.version) { return }
    $script:autoBuildId = [string]$script:buildId
    $script:autoBuildName = [string]$b.name
    $repo = [string]$b.updateRepo
    $chan = if ([string]$b.channel -eq 'pre') { 'pre' } else { 'stable' }
    $filter = [string]$b.assetFilter
    $releasesUrls = (@(Get-ReleaseCandidateUrls $b 'list' '' 50) -join '|')
    try {
        $script:autoBuildJob = Start-Job -ScriptBlock {
            param($urlsCsv, $chan, $filter)
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                $h = @{ 'User-Agent'='Spectre-Launcher-VI'; 'Accept'='application/json' }
                $allRels = @()
                foreach ($url in @($urlsCsv -split '\|')) {
                    if (-not $url) { continue }
                    try {
                        $resp = Invoke-RestMethod -Uri $url -Headers $h -TimeoutSec 8
                        if ($resp) {
                            foreach ($one in @($resp)) { if ($null -ne $one) { $allRels += $one } }
                        }
                    } catch { }
                }
                if ($allRels.Count -eq 0) { throw 'nessuna release trovata' }
                $hasAsset = {
                    param($rel)
                    if (-not $filter) { return $true }
                    if ($filter -eq 'windows-nvidia') {
                        return (@($rel.assets | Where-Object { $_.name -match 'windows' -and $_.name -notmatch 'amd|arc|linux|proton' }).Count -gt 0)
                    }
                    return (@($rel.assets | Where-Object { $_.name -match [regex]::Escape($filter) }).Count -gt 0)
                }
                # Multiple release sources (e.g. Codefloe + GTA Hub mirror): pick the copy of each tag that carries assets.
                $byTag = @{}
                foreach ($rel in $allRels) {
                    if (-not $rel -or -not $rel.tag_name) { continue }
                    $tg = [string]$rel.tag_name
                    if (-not $byTag.ContainsKey($tg)) { $byTag[$tg] = $rel; continue }
                    $cur = $byTag[$tg]
                    $curOk = & $hasAsset $cur
                    $newOk = & $hasAsset $rel
                    if ((-not $curOk -and $newOk) -or ($curOk -eq $newOk -and @($rel.assets).Count -gt @($cur.assets).Count)) { $byTag[$tg] = $rel }
                }
                $rels = @($byTag.Values)
                $cands = @($rels | Where-Object {
                    if ($_.draft) { return $false }
                    $isLinux = [string]$_.tag_name -match '(?i)linux|proton'
                    if ($isLinux) { return $false }
                    return (& $hasAsset $_)
                })
                if ($chan -eq 'pre') {
                    $pre = @($cands | Where-Object { $_.prerelease })
                    if ($pre.Count -gt 0) { $cands = $pre }
                } else {
                    $stable = @($cands | Where-Object { -not $_.prerelease })
                    if ($stable.Count -gt 0) { $cands = $stable }
                }
                $rel = $cands | Sort-Object { [datetime]$_.published_at } -Descending | Select-Object -First 1
                if (-not $rel) { throw 'nessuna release trovata' }
                [pscustomobject]@{ Tag = [string]$rel.tag_name; Error = '' }
            } catch {
                [pscustomobject]@{ Tag = ''; Error = $_.Exception.Message }
            }
        } -ArgumentList $releasesUrls, $chan, $filter
    } catch {
        Add-Log ('Auto build update: ' + $_.Exception.Message)
        return
    }
    $script:autoBuildTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:autoBuildTimer.Interval = [TimeSpan]::FromSeconds(1)
    $script:autoBuildTimer.Add_Tick({
        $script:lastTimer = 'autoBuild'
        try {
            $job = $script:autoBuildJob
            if (-not $job) { $script:autoBuildTimer.Stop(); return }
            if ($job.State -notin @('Completed', 'Failed')) { return }
            $res = $null
            try { $res = @($job | Receive-Job -ErrorAction SilentlyContinue) | Select-Object -First 1 } catch { }
            Remove-Job $job -Force -ErrorAction SilentlyContinue
            $script:autoBuildJob = $null
            $script:autoBuildTimer.Stop()
            if (-not $res -or $res.Error -or -not $res.Tag) { if ($res -and $res.Error) { Add-Log ('Auto build update: ' + $res.Error) }; return }
            $buildId = [string]$script:autoBuildId
            $buildName = [string]$script:autoBuildName
            $installed = Get-BuildInfoTag $script:cfg.builds.$buildId
            if ([string]$installed -eq [string]$res.Tag) { return }
            $script:pendingBuildUpdate = @{ Id = $buildId; Tag = $res.Tag }
            $script:buildUpdateTags[$buildId] = $res.Tag
            try { Update-DefaultBuildList } catch { }
            Show-Notification (T 'app.title') ((T 'build.updateAvailable') -f $buildName, $res.Tag) 'info' 20 (T 'launcher.updateNow') {
                if ($script:pendingBuildUpdate) {
                    Set-Build $script:pendingBuildUpdate.Id
                    Prepare-Selected
                }
            }
        } catch {
            try { Add-LogT 'log.autoBuildTimer' @($_.Exception.Message) } catch { }
        }
    })
    $script:autoBuildTimer.Start()
}

# Timers
$script:buildTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:buildTimer.Interval = [TimeSpan]::FromSeconds(1)
$script:buildTimer.Add_Tick({
    $script:lastTimer = 'build'
    if (-not $script:buildProc) { $script:buildTimer.Stop(); return }
    if ($script:buildLog -and (Test-Path -LiteralPath $script:buildLog)) {
        $all = @(Get-Content -LiteralPath $script:buildLog -ErrorAction SilentlyContinue)
        if ($all.Count -gt $script:buildLogLines) {
            $new = $all[$script:buildLogLines..($all.Count - 1)]
            foreach ($l in $new) { Add-Log ('  ' + $l) }
            $script:buildLogLines = $all.Count
        }
    }
    if ($script:buildProc.HasExited) {
        $code = $script:buildProc.ExitCode
        $script:buildTimer.Stop()
        Set-Bar 100; Pump
        $b = $script:cfg.builds.($script:buildIdRunning)
        if ($code -eq 0) {
            Add-LogT 'msg.compileDone'
            $srcCtx = $script:sourceBuildCtx
            if ($srcCtx -and [string]$srcCtx.BuildId -eq [string]$script:buildIdRunning) {
                $script:sourceBuildCtx = $null
                try {
                    if (-not (Complete-SourceBuild $b $srcCtx)) { $script:postCompilePrepare = $false; $script:postCompileBuild = '' }
                } catch {
                    Add-LogT 'log.sourceInstallFail' @($_.Exception.Message)
                    Show-Notification (T 'app.title') ((T 'log.sourceInstallFail') -f $_.Exception.Message) 'error' 10
                }
            } else {
                if ($b.custom) { $null = Resolve-CustomExe $b; try { Initialize-CustomBuild $b } catch { } }
                try {
                    if ($git) { $head = "$(& $git -C (Get-RepoPath $b) rev-parse HEAD 2>$null)".Trim() }
                    $bi = Get-BuildInfoPath $b
                    if ($bi) {
                        $keep = @()
                        if (Test-Path -LiteralPath $bi) { $keep = @(Get-Content -LiteralPath $bi -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch '^(commit|built)=' }) }
                        @($keep + "commit=$head" + "built=$((Get-Date).ToString('o'))") | Set-Content -LiteralPath $bi -Encoding ASCII
                    }
                    if ($b.launchMode -eq 'cmd') {
                        $rt = Get-RuntimePath $b
                        $bin = Join-Path $rt 'bin'
                        if (Test-Path -LiteralPath $bin) { Copy-Item -LiteralPath (Get-ExePath $b) -Destination (Join-Path $bin 'larp.exe') -Force }
                    }
                } catch { }
            }
            if ($b -and $b.custom) {
                try { Initialize-CustomBuild $b } catch { }
                if ($b.process -eq 'larp') { Sync-LarpRuntimeLibs $b }
            }
            if ($script:postCompilePrepare -and [string]$script:postCompileBuild -eq [string]$script:buildIdRunning) {
                $script:postCompilePrepare = $false
                $script:postCompileBuild = ''
                try { Start-PostCompilePrepare $b } catch { Add-LogT 'log.preparePipeline' @($_.Exception.Message) }
            }
        } else { Add-LogT 'log.compileFail' @($code); $script:postCompilePrepare = $false; $script:postCompileBuild = ''; $script:sourceBuildCtx = $null }
        $script:buildProc = $null
        Start-Sleep -Milliseconds 500
        Set-Bar 0
        Update-Status
    } elseif ($ui.Bar.Value -lt 90) { Set-Bar ($ui.Bar.Value + 2) }
})

$script:updateTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:updateTimer.Interval = [TimeSpan]::FromMilliseconds(500)
$script:updateTimer.Add_Tick({
    $script:lastTimer = 'update'
    $phase = $null
    if ($script:updateStatusPath -and (Test-Path -LiteralPath $script:updateStatusPath)) {
        try {
            $kv = @{}
            foreach ($l in Get-Content -LiteralPath $script:updateStatusPath -ErrorAction SilentlyContinue) { if ($l -match '^(\w+)=(.*)$') { $kv[$matches[1]] = $matches[2] } }
            if ($kv.ContainsKey('percent')) { Set-Bar ([double]$kv['percent']) }
            if ($kv.ContainsKey('message') -and $kv['message'] -ne $script:lastUpdateMsg) { Add-Log $kv['message']; $script:lastUpdateMsg = $kv['message'] }
            if ($kv.ContainsKey('phase')) { $phase = $kv['phase'] }
        } catch { }
    }
    if ($phase -eq 'done' -or $phase -eq 'error') {
        $script:updateTimer.Stop()
        Add-Log $(if ($phase -eq 'done') { 'Aggiorna & Prepara: completato.' } else { 'Aggiorna & Prepara: ERRORE.' })
        $script:updateRunning = $false; $script:updateProc = $null
        Set-Bar $(if ($phase -eq 'done') { 100 } else { 0 })
        Update-Status
        return
    }
    if ($script:updateProc -and $script:updateProc.HasExited -and $script:updateRunning) {
        $script:updateTimer.Stop()
        Add-LogT 'log.prepareEnded' @($script:updateProc.ExitCode)
        $script:updateRunning = $false; $script:updateProc = $null
        Set-Bar 0
        Update-Status
    }
})

# Events
$ui.Header.Add_MouseLeftButtonDown({
    $src = $_.OriginalSource
    $isButton = $false
    while ($src) {
        if ($src -is [System.Windows.Controls.Button]) { $isButton = $true; break }
        try { $src = [System.Windows.Media.VisualTreeHelper]::GetParent($src) } catch { break }
    }
    if ($isButton) { return }
    $script:dragging = $true
    try {
        if ($statusTimer) { $statusTimer.Stop() }
        $win.DragMove()
    } catch {
        Add-LogT 'log.windowDrag' @($_.Exception.Message)
    } finally {
        $script:dragging = $false
        try { if ($statusTimer) { $statusTimer.Start() } } catch { }
    }
})
$ui.DragHandle.Add_MouseLeftButtonDown({
    $_.Handled = $true
    $script:dragging = $true
    try {
        if ($statusTimer) { $statusTimer.Stop() }
        $win.DragMove()
    } catch {
        Add-LogT 'log.windowDrag' @($_.Exception.Message)
    } finally {
        $script:dragging = $false
        try { if ($statusTimer) { $statusTimer.Start() } } catch { }
    }
})
$ui.BtnMin.Add_Click({ $win.WindowState = 'Minimized' })
$ui.BtnX.Add_Click({ $win.Close() })
$ui.BtnNavHome.Add_Click({ Show-Page 'home' })
$ui.BtnNavBuild.Add_Click({ Show-Page 'build' })
$ui.BtnNavCustom.Add_Click({ Show-Page 'custom'; Update-CustomList })
$ui.BtnNavLaunch.Add_Click({ Show-Page 'launch'; Refresh-LaunchOptions })
$ui.BtnNavOptimize.Add_Click({ Show-Page 'optimize'; Refresh-OptimizePage })
$ui.BtnNavServers.Add_Click({ Show-Page 'servers' })
$ui.BtnServersRefresh.Add_Click({ Open-ServersPage -Force })
$ui.PnlServers.AddHandler([System.Windows.Controls.Button]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($s, $e)
    Join-Server ([string]$e.OriginalSource.Tag)
})
$ui.BtnServersSite.Add_Click({ Start-Process $script:serversSite })
$ui.TxtServersSearch.Add_TextChanged({ try { Refresh-ServersPage } catch { } })
$ui.BtnNavMods.Add_Click({ Show-Page 'mods'; Refresh-ModsPage })
$ui.BtnNavOverlay.Add_Click({ Show-Page 'overlay'; Update-Status })
$ui.BtnNavSaves.Add_Click({ Show-Page 'saves' })
$ui.BtnNavUpdates.Add_Click({ Show-Page 'updates' })
$ui.BtnNavPipes.Add_Click({ Show-Page 'pipes' })
$ui.BtnNavPatch.Add_Click({ Show-Page 'patch' })
$ui.BtnNavLauncher.Add_Click({ Show-Page 'launcher' })
$ui.BtnPlay.Add_Click({ Start-SelectedGame })
$ui.BtnQuickSetup.Add_Click({ Start-QuickSetup })
$ui.BtnClose.Add_Click({ Close-SelectedGame })
$ui.BtnHomeBuild.Add_Click({ Show-Page 'build' })
$ui.BtnHomeLaunch.Add_Click({ Show-Page 'launch'; try { Refresh-LaunchOptions } catch { } })
$ui.BtnGuide.Add_Click({ Show-Guide })
if ($ui.BtnFilterAmd) { $ui.BtnFilterAmd.Add_Click({ Toggle-BuildFilter 'gpu' 'AMD' }) }
if ($ui.BtnFilterNvidia) { $ui.BtnFilterNvidia.Add_Click({ Toggle-BuildFilter 'gpu' 'NVIDIA' }) }
if ($ui.BtnFilterIntel) { $ui.BtnFilterIntel.Add_Click({ Toggle-BuildFilter 'gpu' 'INTEL' }) }
if ($ui.BtnFilterWindows) { $ui.BtnFilterWindows.Add_Click({ Toggle-BuildFilter 'os' 'Windows' }) }
if ($ui.BtnFilterLinux) { $ui.BtnFilterLinux.Add_Click({ Toggle-BuildFilter 'os' 'Linux' }) }
if ($ui.BtnFilterAll) { $ui.BtnFilterAll.Add_Click({ $script:filterGpus = @(); $script:filterOs = @(); Update-BuildFilterButtons; Update-DefaultBuildList }) }
if ($ui.TxtSearch) {
    $ui.TxtSearch.Add_TextChanged({ try { Update-SearchResults } catch { } })
    $ui.TxtSearch.Add_KeyDown({
        param($sender, $e)
        if ($e.Key -eq 'Return') {
            if ($script:searchMatches -and @($script:searchMatches).Count -gt 0) { Invoke-SearchResult $script:searchMatches[0]; $e.Handled = $true }
        } elseif ($e.Key -eq 'Escape') {
            $ui.TxtSearch.Text = ''
            if ($ui.PnlSearchResults) { $ui.PnlSearchResults.Visibility = 'Collapsed' }
            $e.Handled = $true
        }
    })
}
if ($ui.BtnSearchClear) { $ui.BtnSearchClear.Add_Click({ $ui.TxtSearch.Text = ''; $ui.TxtSearch.Focus(); try { Update-SearchResults } catch { } }) }
$ui.LstDefaultBuilds.Add_SelectionChanged({ $it = $ui.LstDefaultBuilds.SelectedItem; if ($it -and $it.Tag -and ([string]$it.Tag -ne [string]$script:buildId)) { Set-Build ([string]$it.Tag) } })
$ui.BtnBuildCheck.Add_Click({ Prepare-Selected })
$ui.BtnBuildCompile.Add_Click({ Compile-Selected })
$ui.BtnBuildFolder.Add_Click({ Open-BuildFolder })
$ui.BtnBuildInstall.Add_Click({ Prepare-Selected })
$ui.BtnManageCustom.Add_Click({ Show-Page 'custom'; Update-CustomList })
$ui.BtnLaunchOptionsSave.Add_Click({ Save-LaunchOptions })
$ui.BtnLaunchOptionsReset.Add_Click({ Reset-LaunchOptions })
$ui.BtnOptimizeSave.Add_Click({ Save-OptimizePage })
$ui.BtnOptimizeReset.Add_Click({ Reset-OptimizePage })
$ui.BtnOptimizeRecommended.Add_Click({ Apply-OptimizePreset 'recommended' })
$ui.BtnOptimizePerformance.Add_Click({ Apply-OptimizePreset 'performance' })
$ui.BtnOptimizeModsOpen.Add_Click({ Open-LarpModsFolder })
$ui.BtnOptimizeModsRefresh.Add_Click({ Refresh-OptimizeMods })
$ui.BtnModsRefresh.Add_Click({
    if ($ui.TxtModsStatus) { $ui.TxtModsStatus.Text = (T 'mods.checking') }
    try { Start-PortWatchSync } catch { }
    Start-ModUpdateCheck
})
$ui.BtnModsFolder.Add_Click({ Open-ModsFolder })
if ($ui.TxtModsSearch) { $ui.TxtModsSearch.Add_TextChanged({ try { Refresh-ModsPage } catch { } }) }
if ($ui.CmbModsCategory) {
    $ui.CmbModsCategory.Add_SelectionChanged({
        if ($script:suppressComboEvents) { return }
        try { Refresh-ModsPage } catch { }
    })
}
if ($ui.ChkModsCompatible) {
    $ui.ChkModsCompatible.Add_Checked({ try { Refresh-ModsPage } catch { } })
    $ui.ChkModsCompatible.Add_Unchecked({ try { Refresh-ModsPage } catch { } })
}
$ui.BtnPresetStable.Add_Click({ Apply-LaunchPreset 'stable' })
$ui.BtnPresetPerformance.Add_Click({ Apply-LaunchPreset 'performance' })
$ui.BtnPresetQuality.Add_Click({ Apply-LaunchPreset 'quality' })
$ui.BtnCustomAdd.Add_Click({ Add-CustomBuild })
$ui.BtnCustomAddZip.Add_Click({ Add-CustomZip })
$ui.BtnCustomExe.Add_Click({ Select-CustomExe })
$ui.BtnCustomDelete.Add_Click({ Remove-CustomBuild })
$ui.BtnImportDlls.Add_Click({ Import-Dlls })
$ui.CmbChannel.Add_SelectionChanged({ Set-SelectedChannel $ui.CmbChannel.SelectedIndex })
$ui.CmbChannelCustom.Add_SelectionChanged({ Set-SelectedChannel $ui.CmbChannelCustom.SelectedIndex })
$ui.CmbVersion.Add_SelectionChanged({ Set-SelectedVersion $ui.CmbVersion })
$ui.CmbVersionCustom.Add_SelectionChanged({ Set-SelectedVersion $ui.CmbVersionCustom })
$ui.CmbGpu.Add_SelectionChanged({ Set-SelectedGpu $ui.CmbGpu.SelectedIndex })
$ui.CmbLogFilter.Add_SelectionChanged({
    if ($script:suppressComboEvents) { return }
    $script:logFilter = switch ($ui.CmbLogFilter.SelectedIndex) { 1 { 'errors' } 2 { 'warnings' } default { 'all' } }
    Refresh-LogView
})
$ui.CmbConsole.Add_SelectionChanged({
    if ($script:suppressComboEvents) { return }
    $b = Get-Build    if ($b) {
        $val = if ($ui.CmbConsole.SelectedIndex -eq 1) { 'series-x' } else { 'series-s' }
        $current = if ([string]$b.console -eq 'series-x') { 'series-x' } else { 'series-s' }
        if ($val -eq $current) { return }
        $b | Add-Member -NotePropertyName console -NotePropertyValue $val -Force
        Save-Config
        $cn = if ($val -eq 'series-x') { 'Series X' } else { 'Series S' }
        Add-LogT 'log.launchGame' @($b.name, $cn)
    }
})
$ui.BtnInstallRelease.Add_Click({ Install-ReleaseFromLink })
$ui.BtnSaveImport.Add_Click({ Import-Saves })
$ui.BtnSaveExport.Add_Click({ Export-Saves })
$ui.BtnRestoreBackup.Add_Click({ Restore-SavesBackup })
$ui.BtnSaveFolder.Add_Click({ Open-SavesFolder })
$ui.LstCustomBuilds.Add_SelectionChanged({ $it = $ui.LstCustomBuilds.SelectedItem; if ($it -and $it.Tag -and ([string]$it.Tag -ne [string]$script:buildId)) { Set-Build ([string]$it.Tag) } })
$ui.BtnCheckUpdates.Add_Click({ Check-BuildUpdate (Get-Build) })
$ui.BtnCheckCommits.Add_Click({ Check-NewCommits })
$ui.BtnInstallCommits.Add_Click({ Install-NewCommits })
$ui.BtnUpdateAll.Add_Click({ Prepare-Selected })
$ui.BtnBackup.Add_Click({ Add-LogT 'log.backupStart'; Set-Bar 30; Pump; Backup-Saves (Get-Build); Set-Bar 100; Add-LogT 'msg.backupDone'; Update-Status; Start-Sleep -Milliseconds 400; Set-Bar 0 })
$ui.BtnTranslate.Add_Click({ $b = Get-Build; if ($b.launchMode -ne 'script') { Add-LogT 'msg.notForBuild'; return }; $run = Join-Path $root 'RUN-REVICTORY.ps1'; $con = if ([string]$b.console -eq 'series-x') { 'series-x' } else { 'series-s' }; Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -NoExit -Command `"& '$run' -Mode translate -BuildId '$($script:buildId)' -Console '$con'`"" })
$ui.BtnWarm.Add_Click({ $b = Get-Build; if ($b.launchMode -ne 'script') { Add-LogT 'msg.notForBuild'; return }; $run = Join-Path $root 'RUN-REVICTORY.ps1'; $con = if ([string]$b.console -eq 'series-x') { 'series-x' } else { 'series-s' }; Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -NoExit -Command `"& '$run' -Mode warm -WarmAll -BuildId '$($script:buildId)' -Console '$con'`"" })
$ui.BtnRebuild.Add_Click({ Rebuild-Selected })
$ui.BtnClear.Add_Click({ Clear-Caches })
$ui.BtnPaging.Add_Click({ Patch-Paging })
$ui.BtnDefender.Add_Click({ Apply-Defender })
$ui.BtnLauncherUpdate.Add_Click({ Check-LauncherUpdate })
$ui.BtnLauncherFolder.Add_Click({ Open-LauncherFolder })
$ui.BtnOpenLogs.Add_Click({ Open-LogsFolder })
$ui.BtnExportDiagnostics.Add_Click({ Export-Diagnostics })
$ui.BtnManualUpdate.Add_Click({ Save-LauncherZip })
$ui.BtnSettings.Add_Click({ Show-Page 'settings'; Update-Status })
$ui.BtnBrowseGame.Add_Click({ Select-GameDir | Out-Null })
$ui.BtnBrowseBcpack.Add_Click({ Select-BcpackPath })
$ui.BtnClearBcpack.Add_Click({ $script:cfg | Add-Member -NotePropertyName bcpackPath -NotePropertyValue '' -Force; Save-Config; Update-Status })
$ui.BtnSaveSettings.Add_Click({ Save-GameSettings })
$ui.ChkModMenu.Add_Click({ $b = Get-Build; if ($b) { Set-ModMenuEnabled $b ([bool]$ui.ChkModMenu.IsChecked) } })
$ui.BtnSettingsUpdate.Add_Click({ Check-LauncherUpdate })
$ui.BtnLangIt.Add_Click({ Apply-Language 'it' })
$ui.BtnLangEn.Add_Click({ Apply-Language 'en' })
if ($ui.CmbTelemetryPos) {
    $ui.CmbTelemetryPos.Add_SelectionChanged({
        if ($script:suppressComboEvents) { return }
        $posList = @('top-center', 'top-left', 'top-right', 'bottom-center', 'bottom-left', 'bottom-right')
        if ($ui.CmbTelemetryPos.SelectedIndex -ge 0 -and $ui.CmbTelemetryPos.SelectedIndex -lt $posList.Count) {
            $script:cfg | Add-Member -NotePropertyName telemetryPosition -NotePropertyValue $posList[$ui.CmbTelemetryPos.SelectedIndex] -Force
            Save-Config
            Write-TelemetryLayout
        }
    })
}
if ($ui.CmbTelemetryScale) {
    $ui.CmbTelemetryScale.Add_SelectionChanged({
        if ($script:suppressComboEvents) { return }
        $scaleList = @(0.8, 1.0, 1.25, 1.5)
        if ($ui.CmbTelemetryScale.SelectedIndex -ge 0 -and $ui.CmbTelemetryScale.SelectedIndex -lt $scaleList.Count) {
            $script:cfg | Add-Member -NotePropertyName telemetryScale -NotePropertyValue $scaleList[$ui.CmbTelemetryScale.SelectedIndex] -Force
            Save-Config
            Write-TelemetryLayout
        }
    })
}
if ($ui.ChkTelemetry) {
    $ui.ChkTelemetry.Add_Click({
        $enabled = [bool]$ui.ChkTelemetry.IsChecked
        $script:cfg | Add-Member -NotePropertyName telemetryEnabled -NotePropertyValue $enabled -Force
        Save-Config
        Write-TelemetryLayout
        $b = Get-Build
        if ($enabled -and $b -and (Get-Process -Name $b.process -ErrorAction SilentlyContinue)) {
            try { Start-TelemetryOverlay $b } catch { }
        }
    })
}
if ($ui.ChkSpeedometer) {
    $ui.ChkSpeedometer.Add_Click({
        $enabled = [bool]$ui.ChkSpeedometer.IsChecked
        $script:cfg | Add-Member -NotePropertyName speedometerEnabled -NotePropertyValue $enabled -Force
        Save-Config
        Write-TelemetryLayout
        $b = Get-Build
        if ($enabled -and $b) {
            if (-not (Get-Process -Name $b.process -ErrorAction SilentlyContinue)) {
                try { Repair-ModMenuIfNeeded $b } catch { }
            }
            try { Update-ModMenuState } catch { }
            if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
                try { Start-TelemetryOverlay $b } catch { }
            }
        } elseif ($b -and ($script:cfg.modMenuEnabled -ne $true)) {
            try { Repair-ModMenuIfNeeded $b } catch { }
            try { Update-ModMenuState } catch { }
        }
    })
}
if ($ui.CmbSpeedUnit) {
    $ui.CmbSpeedUnit.Add_SelectionChanged({
        if ($script:suppressComboEvents) { return }
        $speedUnits = @('kmh', 'mph')
        if ($ui.CmbSpeedUnit.SelectedIndex -ge 0 -and $ui.CmbSpeedUnit.SelectedIndex -lt $speedUnits.Count) {
            $script:cfg | Add-Member -NotePropertyName speedometerUnit -NotePropertyValue $speedUnits[$ui.CmbSpeedUnit.SelectedIndex] -Force
            Save-Config
            Write-TelemetryLayout
        }
    })
}

# Preload: native build repository availability check (background, non-blocking)
$script:repoCheckTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:repoCheckTimer.Interval = [TimeSpan]::FromMilliseconds(350)
$script:repoCheckTimer.Add_Tick({
    $script:lastTimer = 'repocheck'
    try { Update-NativeBuildAvailabilityCheck } catch { }
})
$script:pwTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:pwTimer.Interval = [TimeSpan]::FromMilliseconds(350)
$script:pwTimer.Add_Tick({
    $script:lastTimer = 'portwatch'
    try { Update-PortWatchSync } catch { }
})

# Init
Update-BuildButtons
Update-DefaultBuildList
Update-CustomList
try {
    foreach ($prop in @($script:cfg.builds.PSObject.Properties)) {
        if (-not $prop.Value -or -not $prop.Value.custom) { continue }
        if ($prop.Value.autoNative -and -not (Test-Path -LiteralPath (Join-Path $root ([string]$prop.Value.repo)))) { continue }
        Initialize-CustomBuild $prop.Value
    }
} catch { }
try { Set-SaveAvatars } catch { }
Update-Splash 60 $script:bootText.builds
Apply-Language $script:lang
Update-Splash 75 $script:bootText.settings
Show-Page 'home'
Update-Status
try { Update-ModMenuState } catch { }
Update-Splash 90 $script:bootText.almost
try { Refresh-LaunchOptions } catch { }
try { [void](Load-PortWatchModsCache) } catch { }
try { Start-ModUpdateCheck } catch { }
Add-LogT 'log.ready'
Add-LogT 'log.build' @((Get-Build).name)
try { Repair-ModMenuIfNeeded (Get-Build) -SkipViseUpdate } catch { }
try { Update-BuildFilterButtons } catch { }
try { Start-NativeBuildAvailabilityCheck } catch { }
try { Start-PortWatchSync } catch { }
Reset-CrashWatch
Update-CrashMonitor

$statusTimer = New-Object System.Windows.Threading.DispatcherTimer
$statusTimer.Interval = [TimeSpan]::FromSeconds(2)
$statusTimer.Add_Tick({
    $script:lastTimer = 'status'
    try {
        if (-not $script:dragging) { Update-Status; Update-CrashMonitor }
    } catch {
        try { Add-LogT 'log.statusTimer' @($_.Exception.Message) } catch { }
    }
})
$statusTimer.Start()

$script:versionTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:versionTimer.Interval = [TimeSpan]::FromMilliseconds(600)
$script:versionTimer.Add_Tick({
    $script:versionTimer.Stop()
    $script:versionPending = $false
    try {
        $b = Get-Build
        if ($b) {
            Fill-VersionCombo $ui.CmbVersion $b
            Fill-VersionCombo $ui.CmbVersionCustom $b
        }
    } catch { }
})

$win.Add_KeyDown({
    param($sender, $e)
    if ($e.Key -eq 'F' -and (([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) -ne 0)) {
        if ($ui.TxtSearch) { $ui.TxtSearch.Focus() | Out-Null; $ui.TxtSearch.SelectAll(); $e.Handled = $true }
    } elseif ($e.Key -eq 'F5') { Check-LauncherUpdate; $e.Handled = $true }
    elseif ($e.Key -eq 'Escape' -and $ui.ModalHost.Visibility -eq 'Visible') {
        $script:modalState.Result = 'Cancel'
        $ui.ModalHost.Visibility = 'Collapsed'
        if ($script:modalFrame) { $script:modalFrame.Continue = $false }
        $e.Handled = $true
    }
})

$win.Dispatcher.Add_UnhandledException({
    param($sender, $e)
    $script:unhandledCount = [int]$script:unhandledCount + 1
    try {
        $errLog = Join-Path $env:TEMP 'spectre-launcher-errors.log'
        $extra = ''
        try {
            $er = $e.Exception.ErrorRecord
            if ($er) {
                $extra = "timer=$($script:lastTimer)`r`nstack=$($er.ScriptStackTrace)`r`npos=$($er.InvocationInfo.PositionMessage)`r`n"
            }
        } catch { }
        $msg = "=== $(Get-Date -Format 's') unhandled #$($script:unhandledCount) ===`r`n$($e.Exception.ToString())`r`n$extra`r`n"
        Add-Content -LiteralPath $errLog -Value $msg -ErrorAction SilentlyContinue
    } catch { }
    try {
        if (((Get-Date) - $script:lastUnhandledLog).TotalSeconds -gt 5) {
            $script:lastUnhandledLog = Get-Date
            Add-LogT 'log.internalError' @($e.Exception.Message)
        }
    } catch { }
    $e.Handled = $true
})

$win.Add_Closed({
    try {
        if ($script:repoCheckTimer) { $script:repoCheckTimer.Stop() }
        if ($script:repoCheckClient) { $script:repoCheckClient.CancelPendingRequests(); $script:repoCheckClient.Dispose() }
        if ($script:pwTimer) { $script:pwTimer.Stop() }
        if ($script:pwClient) { $script:pwClient.CancelPendingRequests(); $script:pwClient.Dispose() }
        Stop-ServersRequest
    } catch { }
})

$win.Add_Loaded({
    try { $win.Activate() | Out-Null; $win.Topmost = $true; $win.Topmost = $false; $win.Focus() | Out-Null } catch { }
    Ensure-GameDir
    try {
        $n = Sync-FamilySaves (Get-Build)
        if ($n -eq 0) { Add-LogT 'log.savesAligned' @((Get-Build).name) }
        try { Refresh-SaveSummary } catch { }
    } catch { Add-LogT 'log.savesSyncFail' @($_.Exception.Message) }
    try { Start-AutoUpdateCheck } catch { }
    try { Start-ViseAutoUpdateCheck } catch { }
    try {
        if (-not $script:launcherAutoTimer) {
            $script:launcherAutoTimer = New-Object System.Windows.Threading.DispatcherTimer
            $script:launcherAutoTimer.Interval = [TimeSpan]::FromMinutes(30)
            $script:launcherAutoTimer.Add_Tick({
                try { Start-AutoUpdateCheck } catch { }
                try { Start-ViseAutoUpdateCheck } catch { }
            })
            $script:launcherAutoTimer.Start()
        }
    } catch { }
    try { Start-AutoBuildUpdateCheck } catch { }
    try { if ($script:versionPending -and $script:versionTimer) { $script:versionTimer.Start() } } catch { }
})

$win.Add_Activated({
    try {
        if (((Get-Date) - $script:lastAutoUpdateCheck).TotalMinutes -ge 10) { Start-AutoUpdateCheck }
    } catch { }
    try {
        if (((Get-Date) - $script:viseLatestCheckedAt).TotalMinutes -ge 60) { Start-ViseAutoUpdateCheck }
    } catch { }
})

if ($Test) {
    $script:testTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:testTimer.Interval = [TimeSpan]::FromSeconds(3)
    $script:testTimer.Add_Tick({ $script:testTimer.Stop(); $win.Close() })
    $script:testTimer.Start()
}
Update-Splash 100 $script:bootText.ready
Start-Sleep -Milliseconds 350
Close-Splash
[void]$win.ShowDialog()




