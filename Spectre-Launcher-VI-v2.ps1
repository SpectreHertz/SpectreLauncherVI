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

# Host .exe (icona in barra, niente processo powershell). Se manca, lo scarica per il prossimo avvio.
if (-not $env:SPECTRE_HOST_ROOT) {
    $hostExe = Join-Path $root 'SpectreLauncherVI.exe'
    if (-not (Test-Path -LiteralPath $hostExe)) {
        try { Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/SpectreHertz/SpectreLauncherVI/main/SpectreLauncherVI.exe' -OutFile $hostExe -UseBasicParsing -TimeoutSec 30 } catch { }
    }
}

$script:lang = 'it'
$script:appVersion = '2.8.0'
$script:buildId = 'revictory'
$script:initializing = $true
$script:dragging = $false
$script:cacheSizeCache = @{}
$script:cfg = $null
$script:buildProc = $null
$script:buildLog = $null
$script:buildLogLines = 0
$script:buildIdRunning = ''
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
$script:dlError = $null
$script:activeDownloadJob = $null
$script:downloadCancelled = $false
$script:logAll = @()
$script:logFilter = 'all'
$script:lastUnhandledLog = [DateTime]::MinValue
$script:unhandledCount = 0
$script:lastTimer = ''

function Save-Config {
    try { $script:cfg | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $configPath -Encoding UTF8 } catch { }
}

if (Test-Path -LiteralPath $configPath) {
    try { $script:cfg = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json } catch { $script:cfg = $null }
}
if (-not $script:cfg -or -not $script:cfg.builds) {
    $script:cfg = [pscustomobject]@{
        language = 'it'; selectedBuild = 'revictory'; launcherVersion = $script:appVersion
        launcherUpdateUrl = 'https://raw.githubusercontent.com/SpectreHertz/SpectreLauncherVI/main/launcher-version.json'
        gameDir = ''
        bcpackPath = ''
        telemetryEnabled = $true
        telemetryPosition = 'top-center'
        telemetryScale = 1.0
        builds = [pscustomobject]@{
            revictory = [pscustomobject]@{
                name='ReVIctory'; repoUrl='https://github.com/ReTerryDavis/ReVIctory'; repo='builds\revictory'
                manifest='Cargo.toml'; exe='target\release\victory.exe'; process='victory'; home='data\revictory'
                cache='cache'; data='data'; buildInfo='builds\revictory\build-info.txt'; launchMode='script'
                launchScript='scripts\AVVIA-REVICTORY.ps1'; closeScript='scripts\CHIUDI-REVICTORY.ps1'
                updateRepo='ReTerryDavis/ReVIctory'; cargoPackage='apps\victory\Cargo.toml'; translate=$true; warm=$true; precompiled=$true
            }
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
                launchScript='series-s.cmd'; closeScript=''; updateRepo='larpcity/larp'
                cargoPackage='apps\larp\Cargo.toml'; translate=$false; warm=$false; precompiled=$true
                console='series-s'; installer='larpcity'; assetFilter='windows-amd'; forceFsr31=$false; preserveLaunch=$false
                telemetry=$true; channelSelect=$true; gpuVendor='amd'; gpuSwitch=$true; savesFrom='larp'
            }
            bogdy = [pscustomobject]@{
                name='Victory Bogdy'; repoUrl='https://github.com/ByBogdy/victory-bogdy'; repo='run-bogdy'
                manifest=''; exe='victory-amd.exe'; process='victory-amd'; runtime=''
                home='run-bogdy'; cache='cache'; data='data'; buildInfo='build-info-bogdy.txt'; launchMode='exe'
                launchScript=''; closeScript=''; updateRepo='ByBogdy/victory-bogdy'
                cargoPackage=''; translate=$false; warm=$false; precompiled=$true
                console='series-s'; installer='bogdy'; assetFilter='x86-64-v3'; launchArgs='run "{game}" --execute'
                envData=$true; telemetry=$true; channelSelect=$true; gpuVendor='amd'; gpuSwitch=$false
            }
        }
    }
    Save-Config
}
if (-not $script:cfg.builds.revictory) { $script:cfg.builds | Add-Member -NotePropertyName revictory -NotePropertyValue ([pscustomobject]@{ name='ReVIctory'; repo='builds\revictory'; manifest='Cargo.toml'; exe='target\release\victory.exe'; process='victory'; home='data\revictory'; cache='cache'; data='data'; buildInfo='builds\revictory\build-info.txt'; launchMode='script'; launchScript='scripts\AVVIA-REVICTORY.ps1'; closeScript='scripts\CHIUDI-REVICTORY.ps1'; updateRepo='ReTerryDavis/ReVIctory'; cargoPackage='apps\victory\Cargo.toml'; translate=$true; warm=$true; precompiled=$true }) -Force }
if (-not $script:cfg.builds.larp) { $script:cfg.builds | Add-Member -NotePropertyName larp -NotePropertyValue ([pscustomobject]@{ name='LARP'; repo='builds\larp'; manifest='Cargo.toml'; exe='bin\larp.exe'; process='larp'; runtime='builds\larp'; home='builds\larp'; cache='cache'; data='data'; buildInfo='builds\larp\build-info.txt'; launchMode='cmd'; launchScript='series-s.cmd'; closeScript=''; updateRepo='iceboerg00/larp-amd'; cargoPackage='apps\larp\Cargo.toml'; translate=$false; warm=$false; precompiled=$true }) -Force }
if (-not $script:cfg.builds.larpcity) { $script:cfg.builds | Add-Member -NotePropertyName larpcity -NotePropertyValue ([pscustomobject]@{ name='LarpCity'; repo='run-larpcity'; manifest='Cargo.toml'; exe='bin\larp.exe'; process='larp'; runtime='run-larpcity'; home='run-larpcity'; cache='cache'; data='data'; buildInfo='build-info-larpcity.txt'; launchMode='cmd'; launchScript='series-s.cmd'; closeScript=''; updateRepo='larpcity/larp'; cargoPackage='apps\larp\Cargo.toml'; translate=$false; warm=$false; precompiled=$true; console='series-s'; installer='larpcity'; assetFilter='windows-amd'; preserveLaunch=$false; telemetry=$true; channelSelect=$true; gpuVendor='amd'; gpuSwitch=$true; savesFrom='larp' }) -Force }
if (-not $script:cfg.builds.bogdy) { $script:cfg.builds | Add-Member -NotePropertyName bogdy -NotePropertyValue ([pscustomobject]@{ name='Victory Bogdy'; repo='run-bogdy'; manifest=''; exe='victory-amd.exe'; process='victory-amd'; home='run-bogdy'; cache='cache'; data='data'; buildInfo='build-info-bogdy.txt'; launchMode='exe'; launchScript=''; closeScript=''; updateRepo='ByBogdy/victory-bogdy'; cargoPackage=''; translate=$false; warm=$false; precompiled=$true; console='series-s'; installer='bogdy'; assetFilter='x86-64-v3'; launchArgs='run "{game}" --execute'; envData=$true; telemetry=$true; channelSelect=$true; gpuVendor='amd'; gpuSwitch=$false }) -Force }
$buildProps = @{
    revictory = @{ installer = 'source'; gpuVendor = ''; gpuSwitch = $false }
    larp = @{ installer = 'larpamd'; forceFsr31 = $true; preserveLaunch = $true; telemetry = $true; gpuVendor = 'amd'; gpuSwitch = $false }
    larpcity = @{ installer = 'larpcity'; assetFilter = 'windows-amd'; preserveLaunch = $false; telemetry = $true; channelSelect = $true; envData = $true; gpuVendor = 'amd'; gpuSwitch = $true; savesFrom = 'larp' }
    bogdy = @{ installer = 'bogdy'; assetFilter = 'x86-64-v3'; launchArgs = 'run "{game}" --execute'; envData = $true; telemetry = $true; channelSelect = $true; gpuVendor = 'amd'; gpuSwitch = $false }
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
if (-not $script:cfg.PSObject.Properties['bcpackPath']) { $script:cfg | Add-Member -NotePropertyName bcpackPath -NotePropertyValue '' -Force }
if (-not $script:cfg.PSObject.Properties['telemetryEnabled']) { $script:cfg | Add-Member -NotePropertyName telemetryEnabled -NotePropertyValue $true -Force }
if (-not $script:cfg.PSObject.Properties['telemetryPosition']) { $script:cfg | Add-Member -NotePropertyName telemetryPosition -NotePropertyValue 'top-center' -Force }
if (-not $script:cfg.PSObject.Properties['telemetryScale']) { $script:cfg | Add-Member -NotePropertyName telemetryScale -NotePropertyValue 1.0 -Force }
Save-Config

$script:lang = [string]$script:cfg.language
if ($script:lang -notin @('it','en')) { $script:lang = 'it' }
$script:buildId = [string]$script:cfg.selectedBuild
$names = @($script:cfg.builds.PSObject.Properties.Name)
if ($names -notcontains $script:buildId) { $script:buildId = 'revictory' }

# Il codice e' la fonte della versione: allinea un config rimasto indietro dopo un update.
try {
    $cfgVer = ([string]$script:cfg.launcherVersion).TrimStart('v', 'V')
    $needSync = -not $cfgVer
    if ($cfgVer) { $needSync = ([version]$cfgVer -lt [version]$script:appVersion) }
    if ($needSync) { $script:cfg.launcherVersion = $script:appVersion; Save-Config }
} catch { }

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
$sub.Text = 'Avvio in corso...'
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
Update-Splash 8 'Avvio...'
Start-Sleep -Milliseconds 250
Update-Splash 20 'Carico interfaccia...'
Start-Sleep -Milliseconds 500

$win = [Windows.Markup.XamlReader]::Parse((Get-Content -LiteralPath $xamlPath -Raw))
Update-Splash 45 'Preparo interfaccia...'
$bgCandidates = @(
    (Join-Path $root 'assets\background.jpg'),
    (Join-Path $root 'builds\revictory\apps\victory\assets\background.jpg'),
    (Join-Path $root 'forks-esterni\ReVIctory\apps\victory\assets\background.jpg')
)
$bgPath = $bgCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $bgPath) {
    try {
        $assetsDir = Join-Path $root 'assets'
        New-Item -ItemType Directory -Force -Path $assetsDir | Out-Null
        $bgDl = Join-Path $assetsDir 'background.jpg'
        Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/SpectreHertz/SpectreLauncherVI/main/assets/background.jpg' -OutFile $bgDl -UseBasicParsing -TimeoutSec 20
        if (Test-Path -LiteralPath $bgDl) { $bgPath = $bgDl }
    } catch { }
}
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
foreach ($n in @('Header','DragHandle','BtnMin','BtnX','BtnSettings','BtnLangIt','BtnLangEn','BtnNavHome','BtnNavBuild','BtnNavCustom','BtnNavLaunch','BtnNavSaves','BtnNavUpdates','BtnNavPipes','BtnNavPatch','BtnNavLauncher','TxtBuildName','TxtBuildState','TxtGame','TxtVersion','PageHome','PageBuild','PageCustom','PageLaunch','PageSaves','PageUpdates','PagePipes','PagePatch','PageLauncher','PageSettings','BtnPlay','BtnClose','BtnQuickSetup','TxtHomeBuild','TxtHomeGame','TxtHomeCache','TxtHomeBackup','BtnBuildRevi','BtnBuildLarp','LstDefaultBuilds','TxtBuildDetails','BtnBuildCheck','BtnBuildCompile','BtnBuildFolder','BtnBuildInstall','BtnManageCustom','BtnCheckUpdates','BtnUpdateAll','BtnBackup','BtnTranslate','BtnWarm','BtnRebuild','BtnClear','BtnPaging','TxtPagingStatus','BtnDefender','TxtLauncherVersion','BtnLauncherUpdate','TxtLauncherUpdateStatus','BtnLauncherFolder','BtnOpenLogs','BtnExportDiagnostics','BtnManualUpdate','CmbLogFilter','TxtGamePath','BtnBrowseGame','BtnSaveSettings','TxtBcpackPath','BtnBrowseBcpack','BtnClearBcpack','ChkTelemetry','CmbTelemetryPos','CmbTelemetryScale','TxtSettingsInfo','BtnSettingsUpdate','TxtCustomUrl','BtnCustomAdd','BtnCustomAddZip','BtnCustomExe','BtnCustomDelete','BtnImportDlls','CmbChannel','CmbChannelCustom','CmbVersion','CmbVersionCustom','CmbConsole','CmbGpu','TxtReleaseUrl','BtnInstallRelease','LstCustomBuilds','TxtCustomStatus','TxtSaveImport','BtnSaveImport','BtnSaveExport','BtnRestoreBackup','BtnSaveFolder','TxtSavesStatus','CmbBackup','TxtSaveMission','TxtSaveTime','ImgJason','TxtAvatarJason','ImgLucia','TxtAvatarLucia','PnlLaunchOptions','TxtExtraArgsLabel','TxtExtraArgs','BtnLaunchOptionsSave','BtnLaunchOptionsReset','BtnPresetStable','BtnPresetPerformance','BtnPresetQuality','TxtLaunchOptionsStatus','ToastStack','ModalHost','ModalCard','ModalContent','PageScroll','Bar','Log')) {
    $ui[$n] = $win.FindName($n)
}

$script:i18n = @{
    it = @{
        'app.title'='Spectre Launcher VI'
        'common.yes'='Sì'; 'common.no'='No'; 'common.cancel'='Annulla'; 'common.ok'='OK'
        'header.drag'='Trascina per spostare'
        'nav.home'='Home'; 'nav.build'='Build'; 'nav.custom'='Build custom'; 'nav.launch'='Opzioni avvio'; 'nav.saves'='Salvataggi'; 'nav.updates'='Aggiornamenti'; 'nav.pipes'='Pipelines e Shader'; 'nav.patch'='Patch'; 'nav.launcher'='Launcher'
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
        'build.revi'='ReVIctory'; 'build.reviDesc'='Fork principale, stabile e testato. Aggiornamenti da ReTerryDavis/ReVIctory.'
        'build.larp'='LARP (AMD)'; 'build.larpDesc'='Fork community per AMD. Aggiornamenti da iceboerg00/larp-amd. Richiede il runtime LARP.'
        'build.larpcity'='LarpCity'; 'build.larpcityDesc'='LarpCity per Windows: release stabile o pre-release/RC, con selettore AMD/NVIDIA.'
        'build.bogdy'='Victory Bogdy'; 'build.bogdyDesc'='BY BOGDY AMD: release stabile o pre-release da ByBogdy/victory-bogdy.'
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
        'build.console'='Avvio:'; 'build.consoleS'='Series S'; 'build.consoleX'='Series X'
        'build.gpu'='GPU:'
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
        'msg.customToolchain'='Per compilare servono Rust e Visual Studio Build Tools (C++).'
        'msg.customToolchainInstall'='Prerequisiti mancanti. Installarli ora con winget? Puo'' richiedere admin, diversi GB e un riavvio.'
        'msg.customToolchainFail'='Installazione prerequisiti non completata.'
        'msg.customCompile'='Compilazione avviata in background.'
        'msg.customExePick'='Scegli l''eseguibile della build.'
        'msg.customNoCustom'='Nessuna build custom selezionata.'
        'updates.title'='Aggiornamenti'; 'updates.check'='Controlla aggiornamenti'; 'updates.checkDesc'='Verifica release e commit della build selezionata.'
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
        'launcher.updateFail'='Aggiornamento non riuscito: '; 'launcher.ready'='Aggiornamento pronto: chiudo e applico...'
        'launchOptions.title'='Opzioni di avvio'; 'launchOptions.desc'='Queste impostazioni vengono applicate quando avvii la build selezionata. Le opzioni disponibili cambiano con la build.'
        'launchOptions.save'='Salva opzioni'; 'launchOptions.reset'='Ripristina'; 'launchOptions.extra'='Argomenti extra'
        'launchOptions.preset'='Preset:'; 'launchOptions.presetStable'='Stabile'; 'launchOptions.presetPerformance'='Prestazioni'; 'launchOptions.presetQuality'='Qualita'
        'launchOptions.presetApplied'='Preset {0} applicato.'; 'launchOptions.presetUnavailable'='Preset non disponibile per questa build.'
        'opt.group.video'='Video'; 'opt.group.performance'='Prestazioni'; 'opt.group.launch'='Avvio'
        'launchOptions.none'='Nessuna opzione predefinita per questa build: usa gli argomenti extra.'
        'launchOptions.saved'='Opzioni di avvio salvate per {0}.'
        'launcher.folder'='Apri cartella launcher'; 'launcher.folderDesc'='Apre la cartella con script e configurazione.'
        'launcher.logs'='Apri cartella log'; 'launcher.logsDesc'='Apre i log della build selezionata.'
        'launcher.diagnostics'='Esporta diagnostica'; 'launcher.diagnosticsDesc'='Crea uno ZIP con configurazione, log e build info.'
        'launcher.diagnosticsDone'='Diagnostica esportata: {0}'
        'launcher.manualUpdate'='Scarica ZIP aggiornamento'; 'launcher.manualUpdateDesc'='Salva l''ultimo ZIP nella cartella Download, senza chiudere il launcher.'
        'launcher.manualUpdateDone'='ZIP salvato: {0}'
        'launcher.logFilter'='Filtro log:'; 'log.all'='Tutto'; 'log.errors'='Solo errori'; 'log.warnings'='Errori e warning'
        'status.build'='Build'; 'status.game'='Gioco'; 'status.cache'='Cache'; 'status.backup'='Backup'
        'status.open'='APERTO'; 'status.closed'='chiuso'; 'status.runtimeMissing'='runtime LARP non installato'; 'status.runtimeReady'='runtime LARP pronto'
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
        'settings.bcpackPick'='Scegli il file BCPack tables'; 'settings.bcpackDesc'='File richiesto da Victory Bogdy. Viene passato come VICTORY_BCPACK_TABLES.'
        'settings.telemetry'='Telemetria F8'
        'settings.telemetryPos'='Posizione:'; 'settings.telemetryScale'='Scala:'
        'telemetry.topCenter'='Alto centro'; 'telemetry.topLeft'='Alto sinistra'; 'telemetry.topRight'='Alto destra'
        'telemetry.bottomCenter'='Basso centro'; 'telemetry.bottomLeft'='Basso sinistra'; 'telemetry.bottomRight'='Basso destra'
        'msg.bcpackMissing'='Victory Bogdy richiede il file BCPack. Impostalo in Impostazioni.'
        'settings.saved'='Impostazioni salvate.'; 'settings.invalid'='Cartella non valida: game_scarlett_master.exe non trovato.'
        'msg.selectGame'='Seleziona la cartella del gioco per iniziare.'; 'msg.gameMissing'='Cartella del gioco non impostata. Vai in Impostazioni.'
        'msg.precompiled'='Build precompilata: usa l''installer o la release per aggiornarla.'
        'msg.precompiledUpdated'='Build precompilata: installata {0} - aggiornata (ultima release {1}).'
        'msg.precompiledNew'='Build precompilata: installata {0} - nuova release {1} disponibile.'
        'msg.larpClose'='LARP: chiudilo con Alt+F4 o dalla X. Il launcher non forza la chiusura, per non perdere la cache delle pipeline.'
        'msg.closeGameFirst'='Chiudi prima il gioco.'
        'msg.closeForRuntime'='Chiudi {0} prima di aggiornare il runtime.'
        'msg.closeForUpdate'='Chiudi {0} prima di aggiornare.'
        'msg.toolchainMissing'='ENSURE-TOOLCHAIN.ps1 assente.'
        'msg.runtimeUpdated'='{0} aggiornato a {1}. Salvataggi, cache e impostazioni sono stati preservati.'
        'msg.bogdyUpdated'='{0} aggiornato a {1}. Il primo avvio puo'' richiedere alcuni minuti per la preparazione shader.'
        'msg.updateFail'='Aggiornamento {0} non riuscito: '
        'confirm.toolchain'='Prerequisiti mancanti. Installarli ora con winget? Puo'' richiedere admin, diversi GB e un riavvio. Mancante: {0}'
        'confirm.clearCaches'='Cancellare shader, pipeline e immagini di {0}? Salvataggi e impostazioni restano.'
        'confirm.prepare'='Aggiorna, ricompila se serve, traduci e scalda {0}? Puo'' richiedere 15-40 minuti.'
        'confirm.openRelease'='Ultima release {0} per {1}. Aprire la pagina?'
        'confirm.larpUpdate'='Aggiornamento LARP disponibile: {0} (installato {1}). Aggiornare ora? Salvataggi, cache e impostazioni restano.'
        'log.crash'='CRASH'; 'log.crashMonitor'='Monitor crash attivo: {0} file di log controllati.'
        'log.crashDump'='Nuovo crash dump rilevato: {0}'
        'log.channel'='Canale aggiornamenti {0}: {1}'
        'log.version'='Versione {0}: {1}'
        'msg.versionFail'='Versioni non disponibili: '
        'download.start'='Scarico {0}...'; 'download.done'='Download completato: {0}'
        'download.cancel'='Annulla'; 'download.cancelled'='Download annullato.'
        'download.shaFail'='Il file scaricato non corrisponde allo SHA256 della release.'
    }
    en = @{
        'app.title'='Spectre Launcher VI'
        'common.yes'='Yes'; 'common.no'='No'; 'common.cancel'='Cancel'; 'common.ok'='OK'
        'header.drag'='Drag to move'
        'nav.home'='Home'; 'nav.build'='Build'; 'nav.custom'='Custom builds'; 'nav.launch'='Launch options'; 'nav.saves'='Saves'; 'nav.updates'='Updates'; 'nav.pipes'='Pipelines & Shaders'; 'nav.patch'='Patch'; 'nav.launcher'='Launcher'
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
        'build.revi'='ReVIctory'; 'build.reviDesc'='Main fork, stable and tested. Updates from ReTerryDavis/ReVIctory.'
        'build.larp'='LARP (AMD)'; 'build.larpDesc'='Community AMD fork. Updates from iceboerg00/larp-amd. Requires the LARP runtime.'
        'build.larpcity'='LarpCity'; 'build.larpcityDesc'='LarpCity for Windows: stable or pre-release/RC, with an AMD/NVIDIA selector.'
        'build.bogdy'='Victory Bogdy'; 'build.bogdyDesc'='BY BOGDY AMD: stable or pre-release from ByBogdy/victory-bogdy.'
        'build.update'='Update build'; 'build.manageCustom'='Custom builds'
        'build.customUrl'='GitHub URL or local ZIP'
        'build.check'='Check build updates'; 'build.compile'='Compile'; 'build.folder'='Open folder'
        'build.install'='Install LARP runtime'; 'build.installDesc'='Downloads and installs the selected release (stable or pre-release), keeping saves, cache and settings.'
        'build.customTitle'='Build custom'; 'build.customDesc'='Aggiungi un fork da GitHub: il launcher clona, rileva, compila e prepara cache/data. La build resta nella lista finche'' non la elimini.'
        'build.customAdd'='Add build'; 'build.customExe'='Set exe'; 'build.customDelete'='Delete'; 'build.customEmpty'='No custom builds.'
        'build.customCount'='{0} custom build(s).'
        'build.customAddZip'='Add from ZIP'
        'msg.customZipPick'='Choose the build ZIP file'
        'msg.customZipInvalid'='The ZIP contains neither a Cargo.toml nor an executable.'
        'build.importDlls'='Import FSR/DLSS DLLs'
        'build.channel'='Channel:'; 'build.channelStable'='Stable'; 'build.channelPre'='Pre-release / RC'
        'build.version'='Version:'; 'build.versionAuto'='Auto (latest)'
        'build.console'='Launch:'; 'build.consoleS'='Series S'; 'build.consoleX'='Series X'
        'build.gpu'='GPU:'
        'build.releaseLink'='Release/tag link (optional):'
        'build.installRelease'='Install release from link'
        'msg.releaseOnlyCustom'='Select a custom build.'
        'msg.releaseUrlInvalid'='Invalid release/tag link. Example: https://github.com/larpcity/larp/releases/tag/v1.2.6-rc.1 or just the tag.'
        'msg.releaseRepoMismatch'='The link is for {0}, but the build uses {1}. Continue anyway?'
        'msg.releaseInstallFail'='Release install failed: '
        'msg.dllNotLarp'='Questa build non e'' LARP: le DLL FSR/DLSS si applicano alle build LARP/LarpCity.'
        'msg.dllManaged'='La build LARP gestita ha gia'' le DLL. Usa "Importa DLL" su una build custom.'
        'msg.dllImported'='Librerie FSR/DLSS (piu'' D3D12 e shader-replace) copiate accanto a larp.exe. Avvia la build: il frame gen sara'' disponibile.'
        'msg.dllImportFail'='DLL import failed. A LARP/LarpCity build or a release with the FULL zip is required.'
        'msg.dllAlready'='Le DLL FSR/DLSS sono gia'' presenti e corrette per questa build.'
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
        'msg.savesChoose'='Importare da un file ZIP (Si'') o da una cartella (No)?'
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
        'msg.customToolchain'='Rust and Visual Studio Build Tools (C++) are required to compile.'
        'msg.customToolchainInstall'='Prerequisiti mancanti. Installarli ora con winget? Puo'' richiedere admin, diversi GB e un riavvio.'
        'msg.customToolchainFail'='Prerequisite installation did not complete.'
        'msg.customCompile'='Compilation started in the background.'
        'msg.customExePick'='Choose the build executable.'
        'msg.customNoCustom'='No custom build selected.'
        'updates.title'='Updates'; 'updates.check'='Check for updates'; 'updates.checkDesc'='Checks releases and commits for the selected build.'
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
        'launcher.updateFail'='Update failed: '; 'launcher.ready'='Update ready: closing and applying...'
        'launchOptions.title'='Launch options'; 'launchOptions.desc'='These settings are applied when you start the selected build. The available options change with the build.'
        'launchOptions.save'='Save options'; 'launchOptions.reset'='Reset'; 'launchOptions.extra'='Extra arguments'
        'launchOptions.preset'='Preset:'; 'launchOptions.presetStable'='Stable'; 'launchOptions.presetPerformance'='Performance'; 'launchOptions.presetQuality'='Quality'
        'launchOptions.presetApplied'='Preset {0} applied.'; 'launchOptions.presetUnavailable'='Preset not available for this build.'
        'opt.group.video'='Video'; 'opt.group.performance'='Performance'; 'opt.group.launch'='Launch'
        'launchOptions.none'='No built-in options for this build: use the extra arguments.'
        'launchOptions.saved'='Launch options saved for {0}.'
        'launcher.folder'='Open launcher folder'; 'launcher.folderDesc'='Opens the folder with scripts and configuration.'
        'launcher.logs'='Open logs folder'; 'launcher.logsDesc'='Opens the selected build logs.'
        'launcher.diagnostics'='Export diagnostics'; 'launcher.diagnosticsDesc'='Creates a ZIP with configuration, logs and build info.'
        'launcher.diagnosticsDone'='Diagnostics exported: {0}'
        'launcher.manualUpdate'='Download update ZIP'; 'launcher.manualUpdateDesc'='Saves the latest ZIP to Downloads without closing the launcher.'
        'launcher.manualUpdateDone'='ZIP saved: {0}'
        'launcher.logFilter'='Log filter:'; 'log.all'='All'; 'log.errors'='Errors only'; 'log.warnings'='Errors and warnings'
        'status.build'='Build'; 'status.game'='Game'; 'status.cache'='Cache'; 'status.backup'='Backup'
        'status.open'='OPEN'; 'status.closed'='closed'; 'status.runtimeMissing'='LARP runtime not installed'; 'status.runtimeReady'='LARP runtime ready'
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
        'settings.bcpackPick'='Choose the BCPack tables file'; 'settings.bcpackDesc'='File required by Victory Bogdy. Passed as VICTORY_BCPACK_TABLES.'
        'settings.telemetry'='F8 telemetry'
        'settings.telemetryPos'='Position:'; 'settings.telemetryScale'='Scale:'
        'telemetry.topCenter'='Top center'; 'telemetry.topLeft'='Top left'; 'telemetry.topRight'='Top right'
        'telemetry.bottomCenter'='Bottom center'; 'telemetry.bottomLeft'='Bottom left'; 'telemetry.bottomRight'='Bottom right'
        'msg.bcpackMissing'='Victory Bogdy requires the BCPack file. Set it in Settings.'
        'settings.saved'='Settings saved.'; 'settings.invalid'='Invalid folder: game_scarlett_master.exe not found.'
        'msg.selectGame'='Select the game folder to start.'; 'msg.gameMissing'='Game folder not set. Open Settings.'
        'msg.precompiled'='Precompiled build: use the installer or release to update it.'
        'msg.precompiledUpdated'='Precompiled build: installed {0} - up to date (latest release {1}).'
        'msg.precompiledNew'='Precompiled build: installed {0} - new release {1} available.'
        'msg.larpClose'='LARP: close it with Alt+F4 or the X. The launcher does not force-close it, to avoid losing the pipeline cache.'
        'msg.closeGameFirst'='Close the game first.'
        'msg.closeForRuntime'='Close {0} before updating the runtime.'
        'msg.closeForUpdate'='Close {0} before updating.'
        'msg.toolchainMissing'='ENSURE-TOOLCHAIN.ps1 is missing.'
        'msg.runtimeUpdated'='{0} updated to {1}. Saves, cache and settings were preserved.'
        'msg.bogdyUpdated'='{0} updated to {1}. The first launch may take a few minutes to prepare shaders.'
        'msg.updateFail'='Updating {0} failed: '
        'confirm.toolchain'='Missing prerequisites. Install them now with winget? This may require admin, several GB and a restart. Missing: {0}'
        'confirm.clearCaches'='Clear shaders, pipelines and images for {0}? Saves and settings stay.'
        'confirm.prepare'='Update, rebuild if needed, translate and warm {0}? This can take 15-40 minutes.'
        'confirm.openRelease'='Latest release {0} for {1}. Open the page?'
        'confirm.larpUpdate'='LARP update available: {0} (installed {1}). Update now? Saves, cache and settings stay.'
        'log.crash'='CRASH'; 'log.crashMonitor'='Crash monitor active: {0} log files watched.'
        'log.crashDump'='New crash dump detected: {0}'
        'log.channel'='Update channel {0}: {1}'
        'log.version'='Version {0}: {1}'
        'msg.versionFail'='Versions unavailable: '
        'download.start'='Downloading {0}...'; 'download.done'='Download complete: {0}'
        'download.cancel'='Cancel'; 'download.cancelled'='Download cancelled.'
        'download.shaFail'='The downloaded file does not match the release SHA256.'
    }
}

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
function Refresh-LogView {
    if (-not $ui.Log) { return }
    $ui.Log.Text = (($script:logAll | Where-Object { Test-LogVisible $_ }) -join "`r`n")
    if ($ui.Log.Text) { $ui.Log.AppendText("`r`n") }
    $ui.Log.ScrollToEnd()
}
function Add-Log([string]$m) {
    $line = ('[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $m)
    $script:logAll += $line
    if ($script:logAll.Count -gt 2000) { $script:logAll = @($script:logAll | Select-Object -Last 2000) }
    if (Test-LogVisible $line) {
        $ui.Log.AppendText($line + "`r`n")
        $ui.Log.ScrollToEnd()
    }
}
function Set-Bar([double]$v) { $ui.Bar.Value = [Math]::Min(100, [Math]::Max(0, $v)) }
function Pump { try { $win.Dispatcher.Invoke([System.Windows.Threading.DispatcherPriority]::Background, [Action]{}) } catch { } }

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
    $remaining = $total
    $script:toastSeq = [int]$script:toastSeq + 1
    $id = $script:toastSeq
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(100)
    $script:toasts[$id] = @{ Timer = $timer; Border = $border }
    $toastsRef = $script:toasts
    $timer.Add_Tick({
        $st = $toastsRef[$id]
        if (-not $st) { $timer.Stop(); return }
        $remaining -= 100
        if ($remaining -le 0) { $timer.Stop(); Close-Notification $border; return }
        $bar.Value = [Math]::Max(0, ($remaining / $total) * 100)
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

function Invoke-DownloadWithProgress([string]$url, [string]$outFile, [string]$label, [string]$expectedSha = '') {
    $dir = Split-Path -Parent $outFile
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    Add-Log ((T 'download.start') -f $label)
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
    Add-Log ((T 'download.done') -f $label)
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
                    Add-Log ((T 'log.crashDump') -f [System.IO.Path]::GetFileName($path))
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
            Add-Log ("[" + (T 'log.crash') + "] " + $msg)
        }
    }
    foreach ($k in @($script:crashWatch.Keys)) {
        if (-not $present.ContainsKey($k.ToLowerInvariant())) { $script:crashWatch.Remove($k) }
    }
    if ($script:crashBaseline) {
        $script:crashBaseline = $false
        Add-Log ((T 'log.crashMonitor') -f $files.Count)
    }
}

function Set-Texts($el, $dict) {
    if ($el -is [System.Windows.DependencyObject]) {
        if ($el -is [System.Windows.FrameworkElement] -and $el.Tag -is [string]) {
            $k = [string]$el.Tag
            if ($dict.ContainsKey($k)) {
                if ($el -is [System.Windows.Controls.Button]) { $el.Content = $dict[$k] }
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
    } finally {
        $script:suppressComboEvents = $false
    }
    $script:cfg.language = $lang
    $script:versionComboBuild = ''
    $script:versionComboCustom = ''
    Save-Config
    Update-LangButtons
    Update-Status
    try { Update-DefaultBuildList } catch { }
    try { Refresh-LaunchOptions } catch { }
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
    if (-not (Test-Path -LiteralPath $exe)) { return @{ Need = $true; Why = 'exe assente' } }
    if ($b.precompiled) { return @{ Need = $false; Why = 'build precompilata' } }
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
        if ($bcShort -ne $headShort) { return @{ Need = $true; Why = "exe da $bcShort, sorgente a $headShort" } }
    }
    return @{ Need = $false; Why = 'allineata' }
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

function Get-LaunchOptionDefs($b) {
    if (-not $b) { return @() }
    $it = ($script:lang -ne 'en')
    $isLarpFamily = ([string]$b.launchMode -eq 'cmd') -or ($b.installer -in @('larpamd', 'larpcity'))
    if ($isLarpFamily) {
        return @(
            @{ id='frame_rate'; label='Frame rate'; kind='choice'; choices=@('default', '30', '40', '60'); default='default'; defaultEnabled=$false; target='ini' },
            @{ id='stream_budget'; label=$(if ($it) { 'Stream budget (MB)' } else { 'Stream budget (MB)' }); kind='text'; default=''; defaultEnabled=$false; target='ini' },
            @{ id='wave_lanes'; label='Wave lanes'; kind='choice'; choices=@('default', '32', '64'); default='default'; defaultEnabled=$false; target='ini' },
            @{ id='fsr_fg_version'; label='FSR FG version'; kind='choice'; choices=@('default', '3.1', '4.0'); default='default'; defaultEnabled=$false; target='ini' },
            @{ id='fg_proxy'; label='FG proxy'; kind='choice'; choices=@('off', 'on'); default='on'; defaultEnabled=$false; target='ini' },
            @{ id='gpu_debug'; label='GPU debug'; kind='choice'; choices=@('off', 'on'); default='on'; defaultEnabled=$false; target='ini' },
            @{ id='pipeline_wait'; label='Pipeline wait'; kind='text'; default='full'; defaultEnabled=$false; target='ini' },
            @{ id='cpu_cores'; label='CPU cores'; kind='choice'; choices=@('fast', 'free', 'title'); default='fast'; defaultEnabled=$false; target='ini' },
            @{ id='compile_threads'; label='Compile threads'; kind='text'; default='max'; defaultEnabled=$false; target='ini' },
            @{ id='antilag2'; label='AntiLag2'; kind='choice'; choices=@('menu', 'off', 'on'); default='menu'; defaultEnabled=$false; target='ini' },
            @{ id='xess_fg'; label='XeSS FG'; kind='choice'; choices=@('off', '2', '3', '4'); default='off'; defaultEnabled=$false; target='ini' },
            @{ id='game_taa'; label='Game TAA'; kind='choice'; choices=@('auto', 'keep'); default='auto'; defaultEnabled=$false; target='ini' },
            @{ id='prompts'; label='Prompts'; kind='choice'; choices=@('auto', 'keys', 'playstation', 'xbox'); default='auto'; defaultEnabled=$false; target='ini' },
            @{ id='intro'; label=$(if ($it) { 'Intro video' } else { 'Intro video' }); kind='switch'; default='off'; defaultEnabled=$false; target='arg'; arg='-Intro' },
            @{ id='borderless'; label='Borderless'; kind='switch'; default='on'; defaultEnabled=$true; target='env'; env='LARP_BORDERLESS'; on='1'; off='0' }
        )
    }
    if ([string]$b.installer -eq 'bogdy') {
        return @(
            @{ id='borderless'; label='Borderless'; kind='switch'; default='on'; defaultEnabled=$true; target='env'; env='VICTORY_BORDERLESS'; on='1'; off='0' },
            @{ id='frameGen'; label='Frame generation'; kind='switch'; default='on'; defaultEnabled=$true; target='env'; env='VICTORY_FSR_FRAMEGEN'; on='1'; off='0' },
            @{ id='rayTracing'; label=$(if ($it) { 'Ray tracing' } else { 'Ray tracing' }); kind='switch'; default='off'; defaultEnabled=$false; target='env'; env='VICTORY_RAY_TRACING'; on='1'; off='0' },
            @{ id='fsrVersion'; label='FSR version'; kind='choice'; choices=@('3', '4'); default='4'; defaultEnabled=$false; target='env'; env='VICTORY_FSR_VERSION' }
        )
    }
    if ([string]$b.process -eq 'victory' -and [string]$b.launchMode -eq 'script') {
        return @(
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
    return @()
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
            $map[[string]$def.env] = if ([string]$def.kind -eq 'switch') { [string]$def.on } else { $st.Value }
        } else {
            $map[[string]$def.env] = if ($def.off) { [string]$def.off } else { $null }
        }
    }
    return $map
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
    foreach ($btn in @($ui.BtnPresetStable, $ui.BtnPresetPerformance, $ui.BtnPresetQuality)) {
        if ($btn) { $btn.IsEnabled = $isLarpFamily }
    }
    $lastGroup = ''
    foreach ($d in $defs) {
        $d.group = switch ([string]$d.id) {
            { $_ -in @('frame_rate', 'stream_budget', 'wave_lanes', 'fsr_fg_version', 'fg_proxy', 'gpu_debug', 'game_taa', 'prompts', 'fsrProfile', 'fsrVersion', 'borderless') } { 'opt.group.video' }
            { $_ -in @('pipeline_wait', 'cpu_cores', 'compile_threads', 'antilag2', 'xess_fg', 'frameGen', 'rayTracing') } { 'opt.group.performance' }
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
        $chk = New-Object System.Windows.Controls.CheckBox
        $chk.Style = $win.FindResource('Toggle')
        $chk.Content = [string]$def.label
        $chk.IsChecked = [bool]$st.Enabled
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
            $inp.IsEnabled = [bool]$st.Enabled
            $inp.VerticalAlignment = 'Center'
            [System.Windows.Controls.Grid]::SetColumn($inp, 1)
            [void]$grid.Children.Add($inp)
        } elseif ([string]$def.kind -eq 'text') {
            $inp = New-Object System.Windows.Controls.TextBox
            $inp.Style = $win.FindResource('Input')
            $inp.Width = 180
            $inp.Text = [string]$st.Value
            $inp.IsEnabled = [bool]$st.Enabled
            $inp.VerticalAlignment = 'Center'
            [System.Windows.Controls.Grid]::SetColumn($inp, 1)
            [void]$grid.Children.Add($inp)
        }
        if ($inp) {
            $handler = { $inp.IsEnabled = [bool]$chk.IsChecked }.GetNewClosure()
            $chk.Add_Click($handler)
        }
        $row.Child = $grid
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
        $enabled = [bool]$row.Check.IsChecked
        $value = ''
        if ($row.Input) {
            if ($row.Input -is [System.Windows.Controls.ComboBox]) { $value = [string]$row.Input.SelectedItem }
            else { $value = [string]$row.Input.Text }
        }
        if ([string]$def.kind -eq 'switch') { $value = if ($enabled) { 'on' } else { 'off' } }
        Set-LaunchOptionState $b $def $enabled $value
    }
    $extra = ''
    if ($ui.TxtExtraArgs) { $extra = ([string]$ui.TxtExtraArgs.Text).Trim() }
    $b | Add-Member -NotePropertyName launchOptions -NotePropertyValue $(if ($b.launchOptions) { $b.launchOptions } else { [pscustomobject]@{} }) -Force
    $b.launchOptions | Add-Member -NotePropertyName extraArgs -NotePropertyValue ([pscustomobject]@{ enabled = [bool]$extra; value = $extra }) -Force
    Apply-LarpLaunchOptions $b
    Save-Config
    if ($ui.TxtLaunchOptionsStatus) { $ui.TxtLaunchOptionsStatus.Text = (T 'launchOptions.saved') -f $b.name }
    Add-Log ((T 'launchOptions.saved') -f $b.name)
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
    Add-Log ((T 'launchOptions.presetApplied') -f $label)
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
    Add-Log ((T 'launchOptions.reset') + " - $($b.name)")
    Refresh-LaunchOptions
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
    return 'system managed'
}
function Test-Runtime($b) {
    if ($b.launchMode -ne 'cmd') { return $true }
    $rt = Get-RuntimePath $b
    if (-not $rt) { return $false }
    if (Test-Path -LiteralPath (Join-Path $rt 'bin\launch.ps1')) { return $true }
    return (Test-Path -LiteralPath (Join-Path $rt $b.launchScript))
}

function Update-Status {
    $b = Get-Build
    $ver = Get-BuildVersion $b
    $commit = Get-BuildCommit $b
    $exe = Get-ExePath $b
    $stamp = if (Test-Path -LiteralPath $exe) { (Get-Item -LiteralPath $exe).LastWriteTime.ToString('dd/MM HH:mm') } else { 'assente' }
    $running = [bool](Get-Process -Name $b.process -ErrorAction SilentlyContinue)
    $cache = Get-CacheMB $b
    $backup = Get-BackupText $b
    $gameState = if ($running) { T 'status.open' } else { T 'status.closed' }
    $runtimeText = ''
    if ($b.launchMode -eq 'cmd') { $runtimeText = if (Test-Runtime $b) { T 'status.runtimeReady' } else { T 'status.runtimeMissing' } }

    $ui.TxtBuildName.Text = "$(T 'status.build'): $($b.name)"
    $ui.TxtBuildState.Text = "v$ver - src $commit`nexe $stamp"
    if ($runtimeText) { $ui.TxtBuildState.Text += "`n$runtimeText" }
    $ui.TxtGame.Text = "$(T 'status.game'): $gameState"
    $ui.TxtGame.Foreground = if ($running) { [System.Windows.Media.Brushes]::LightGreen } else { [System.Windows.Media.Brushes]::Gainsboro }
    $ui.TxtVersion.Text = "Launcher v$($script:cfg.launcherVersion) - $($script:lang.ToUpper())"

    $ui.TxtHomeBuild.Text = "$(T 'home.buildLabel'): $($b.name)  |  v$ver  |  src $commit"
    $ui.TxtHomeGame.Text = "$(T 'home.gameLabel'): $gameState"
    $ui.TxtHomeCache.Text = "$(T 'home.cacheLabel'): $cache MB"
    $ui.TxtHomeBackup.Text = "$(T 'home.backupLabel'): $backup"

    $details = "Repo: $((Get-RepoPath $b))`nExe: $exe`nCommit: $commit`nBuild info: $(Get-BuildInfoPath $b)"
    if ($b.launchMode -eq 'cmd') { $details += "`nRuntime: $(Get-RuntimePath $b) ($runtimeText)" }
    $ui.TxtBuildDetails.Text = $details
    $ui.TxtLauncherVersion.Text = "Launcher v$($script:cfg.launcherVersion)`nConfig: $configPath"
    $ui.TxtLauncherUpdateStatus.Text = if ($script:cfg.launcherUpdateUrl) { "Manifest: $($script:cfg.launcherUpdateUrl)" } else { T 'msg.launcherNoUrl' }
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
    $ui.TxtSettingsInfo.Text = "Launcher v$($script:cfg.launcherVersion)`nConfig: $configPath`nGame: $($script:cfg.gameDir)`nBCPack: $($script:cfg.bcpackPath)`nBuild: $($b.name)"
    $pre = [bool]$b.precompiled
    $manifestPath = Get-ManifestPath $b
    $manifestExists = if ($manifestPath) { Test-Path -LiteralPath $manifestPath } else { $false }
    if ($ui.BtnBuildCompile) { $ui.BtnBuildCompile.IsEnabled = (-not $pre) -and $manifestExists }
    if ($ui.BtnBuildCheck) { $ui.BtnBuildCheck.IsEnabled = [bool]$b.updateRepo -or [bool]$b.custom -or [bool]$b.installer }
    if ($ui.BtnUpdateAll) { $ui.BtnUpdateAll.IsEnabled = ((-not $pre) -and $manifestExists) -or [bool]$b.installer -or [bool]$b.custom }

    $ui.BtnPlay.IsEnabled = -not $running
    $ui.BtnClose.IsEnabled = $running
    if ($ui.BtnBuildInstall) {
        $ui.BtnBuildInstall.IsEnabled = [bool]$b.installer
        $ui.BtnBuildInstall.ToolTip = if ($b.installer) { T 'build.installDesc' } else { '' }
    }
    $scriptMode = ($b.launchMode -eq 'script')
    $ui.BtnTranslate.IsEnabled = $scriptMode
    $ui.BtnWarm.IsEnabled = $scriptMode
    $ui.BtnRebuild.IsEnabled = $scriptMode
    $ui.BtnClear.IsEnabled = $true
    $isLarpCustom = [bool]$b.custom -and ($b.process -eq 'larp' -or ([IO.Path]::GetFileNameWithoutExtension([string]$b.exe) -eq 'larp'))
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
                Fill-VersionCombo $ui.CmbVersion $b
                $script:versionComboBuild = [string]$script:buildId
            }
            Sync-VersionSelection $ui.CmbVersion $b
        }
        if ($ui.CmbVersionCustom) {
            if ($script:versionComboCustom -ne [string]$script:buildId) {
                Fill-VersionCombo $ui.CmbVersionCustom $b
                $script:versionComboCustom = [string]$script:buildId
            }
            Sync-VersionSelection $ui.CmbVersionCustom $b
        }
        if ($ui.CmbConsole) {
            $supportsConsole = @('larp', 'victory') -contains [string]$b.process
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
        }
    } finally {
        $script:suppressComboEvents = $false
    }
}

function Update-DefaultBuildList {
    if (-not $ui.LstDefaultBuilds) { return }
    $ui.LstDefaultBuilds.Items.Clear()
    $defaults = @($script:cfg.builds.PSObject.Properties | Where-Object { -not $_.Value.custom })
    foreach ($p in $defaults) {
        $li = New-Object System.Windows.Controls.ListBoxItem
        $li.Tag = $p.Name
        $sp = New-Object System.Windows.Controls.StackPanel
        $head = New-Object System.Windows.Controls.StackPanel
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
        $descKey = switch ($p.Name) {
            'revictory' { 'build.reviDesc' }
            'larp' { 'build.larpDesc' }
            'larpcity' { 'build.larpcityDesc' }
            'bogdy' { 'build.bogdyDesc' }
            default { '' }
        }
        if ($descKey) {
            $t2 = New-Object System.Windows.Controls.TextBlock
            $t2.Text = T $descKey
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
function Show-Page([string]$name) {
    $pages = @{ home = $ui.PageHome; build = $ui.PageBuild; custom = $ui.PageCustom; updates = $ui.PageUpdates; pipes = $ui.PagePipes; patch = $ui.PagePatch; launch = $ui.PageLaunch; saves = $ui.PageSaves; launcher = $ui.PageLauncher; settings = $ui.PageSettings }
    foreach ($k in $pages.Keys) { $pages[$k].Visibility = if ($k -eq $name) { 'Visible' } else { 'Collapsed' } }
    $nav = @{ home = $ui.BtnNavHome; build = $ui.BtnNavBuild; custom = $ui.BtnNavCustom; updates = $ui.BtnNavUpdates; pipes = $ui.BtnNavPipes; patch = $ui.BtnNavPatch; launch = $ui.BtnNavLaunch; saves = $ui.BtnNavSaves; launcher = $ui.BtnNavLauncher }
    $on = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#33FF3D8B')
    foreach ($k in $nav.Keys) { $nav[$k].Background = if ($k -eq $name) { $on } else { [System.Windows.Media.Brushes]::Transparent } }
    if ($name -eq 'saves' -or $name -eq 'home') { try { Refresh-SaveSummary } catch { } }
    if ($name -eq 'saves') { try { Refresh-BackupList } catch { } }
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
    $script:cfg.selectedBuild = $id
    Save-Config
    Update-BuildButtons
    Update-Status
    Add-Log ("$(T 'msg.selected'): $($script:cfg.builds.$id.name)")
    Reset-CrashWatch
    Update-CrashMonitor
    try { Refresh-LaunchOptions } catch { }
    try { Refresh-SaveSummary } catch { }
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
    Add-Log ((T 'log.channel') -f $b.name, $ch)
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
    if ([string]$b.installer -eq 'larpcity' -or $script:buildId -eq 'larpcity') {
        if ($vendor -eq 'nvidia') {
            $b.repo = 'run-larpcity-nvidia'; $b.runtime = 'run-larpcity-nvidia'; $b.home = 'run-larpcity-nvidia'
            $b.buildInfo = 'build-info-larpcity-nvidia.txt'; $b.assetFilter = 'windows-nvidia'
        } else {
            $b.repo = 'run-larpcity'; $b.runtime = 'run-larpcity'; $b.home = 'run-larpcity'
            $b.buildInfo = 'build-info-larpcity.txt'; $b.assetFilter = 'windows-amd'
        }
    }
    Save-Config
    Update-DefaultBuildList
    Update-Status
    try { Refresh-LaunchOptions } catch { }
    Add-Log ("GPU $($b.name): $($vendor.ToUpperInvariant())")
}

function Expand-RepoArchive([string]$repoUrl, [string]$dest, [string]$ref = 'HEAD') {
    $base = ($repoUrl.TrimEnd('/') -replace '\.git$', '')
    if ($base -notmatch '^https://github\.com/[^/]+/[^/]+$') { throw 'URL GitHub non valido' }
    $zip = Join-Path $env:TEMP ('spectre-repo-' + [guid]::NewGuid().ToString('N') + '.zip')
    $tmp = Join-Path $env:TEMP ('spectre-repo-' + [guid]::NewGuid().ToString('N'))
    try {
        Invoke-WebRequest -Uri ($base + '/archive/' + $ref + '.zip') -OutFile $zip -UseBasicParsing -TimeoutSec 300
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
            Add-Log 'ENSURE-TOOLCHAIN.ps1 scaricato.'
        } catch { Add-Log ('Download ENSURE fallito: ' + $_.Exception.Message) }
    }
    if (-not (Test-Path -LiteralPath $ensure)) {
        Show-Notification (T 'app.title') (T 'msg.toolchainMissing') 'error' 10
        return $false
    }
    Add-Log 'Installazione prerequisiti (UAC)...'
    try {
        Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$ensure`"" -Wait -WindowStyle Normal
    } catch {
        Add-Log ('UAC: ' + $_.Exception.Message)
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
    $customs = @($script:cfg.builds.PSObject.Properties | Where-Object { $_.Value.custom })
    foreach ($p in $customs) {
        $li = New-Object System.Windows.Controls.ListBoxItem
        $li.Content = [string]$p.Value.name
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
                Add-Log "Scarico le librerie FSR/DLSS per $($b.name)..."
                $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$($b.updateRepo)/releases/latest" -Headers @{ 'User-Agent'='Spectre-Launcher-VI' } -TimeoutSec 20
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
                        Add-Log "Librerie LARP pronte: $($rel.tag_name) ($($asset.name))"
                    } else {
                        Add-Log 'Librerie LARP: cartella bin/fsr non trovata nello zip.'
                    }
                    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
                    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
                }
            } catch { Add-Log ('Librerie LARP: ' + $_.Exception.Message) }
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
    if ($copied -gt 0) { Add-Log "Copiate $copied cartelle runtime (fsr/dlss/D3D12/shader-replace) in $exeDir" }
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
    Add-Log "Importo le DLL FSR/DLSS in $($b.name)..."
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

function Add-CustomBuild {
    $url = ([string]$ui.TxtCustomUrl.Text).Trim()
    if ($url -notmatch '^https://github\.com/([^/]+)/([^/#?]+?)(?:\.git)?/?$') {
        Show-Notification (T 'app.title') ((T 'msg.customUrlInvalid')) 'warning' 8
        return
    }
    $owner = $Matches[1]
    $repoName = $Matches[2]
    $slug = Get-CustomSlug $repoName
    $dest = Join-Path $root "builds\custom\$slug"
    New-Item -ItemType Directory -Force -Path (Join-Path $root 'builds\custom') | Out-Null
    Add-Log ((T 'msg.customCloning') + " $owner/$repoName")
    $ui.TxtCustomStatus.Text = (T 'msg.customCloning')
    $cloneOk = $false
    if ($git) {
        try {
            & $git clone --depth 1 --single-branch $url $dest 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath (Join-Path $dest '.git'))) { $cloneOk = $true }
        } catch { }
    }
    if (-not $cloneOk) {
        if ($git) { Add-Log (T 'msg.customZipFallback') } else { Add-Log (T 'msg.customNoGitZip') }
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue }
        try {
            Expand-RepoArchive $url $dest
            $cloneOk = $true
        } catch {
            Add-Log ((T 'msg.customCloneFail') + $_.Exception.Message)
            if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue }
            Show-Notification (T 'app.title') (((T 'msg.customCloneFail') + $_.Exception.Message)) 'error' 10
            return
        }
    }
    Add-Log ("Sorgente pronto: $dest")
    $manifestRel = ''
    foreach ($rel in @('apps\victory\Cargo.toml', 'apps\larp\Cargo.toml', 'Cargo.toml')) {
        if (Test-Path -LiteralPath (Join-Path $dest $rel)) { $manifestRel = $rel; break }
    }
    $exeRel = ''
    foreach ($rel in @('target\release\victory.exe', 'target\release\larp.exe', 'bin\larp.exe')) {
        if (Test-Path -LiteralPath (Join-Path $dest $rel)) { $exeRel = $rel; break }
    }
    $pkgName = ''
    if ($manifestRel) {
        try {
            $mt = Get-Content -LiteralPath (Join-Path $dest $manifestRel) -Raw
            if ($mt -match '(?m)^\s*name\s*=\s*"([^"]+)"') { $pkgName = $Matches[1] }
        } catch { }
        if (-not $exeRel -and $pkgName) { $exeRel = "target\release\$pkgName.exe" }
    }
    if ($manifestRel -and -not $exeRel) {
        # Binario atteso dopo la compilazione: non chiedere un file che non esiste ancora.
        $fallbackName = if ($pkgName) { $pkgName } else { $repoName }
        $exeRel = "target\release\$fallbackName.exe"
    }
    if (-not $exeRel) {
        $cand = Get-ChildItem -LiteralPath (Join-Path $dest 'target\release') -Filter *.exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $cand) { $cand = Get-ChildItem -LiteralPath (Join-Path $dest 'bin') -Filter *.exe -ErrorAction SilentlyContinue | Select-Object -First 1 }
        if (-not $cand) { $cand = Get-ChildItem -LiteralPath $dest -Filter *.exe -ErrorAction SilentlyContinue | Select-Object -First 1 }
        if ($cand) { $exeRel = $cand.FullName.Substring($dest.Length).TrimStart('\') }
    }
    if ($manifestRel) {
        $tc = Test-CargoToolchain
        if (-not $tc.Ok) {
            if (-not (Install-Toolchain $tc.Why)) {
                Add-Log (T 'msg.customToolchainFail')
                Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
                return
            }
        }
    }
    if (-not $exeRel) {
        Add-Type -AssemblyName System.Windows.Forms
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = T 'msg.customExePick'
        $dlg.Filter = 'Executable|*.exe'
        $dlg.InitialDirectory = $dest
        if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
            Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
            return
        }
        $exeRel = $dlg.FileName.Substring($dest.Length).TrimStart('\')
    }
    $process = [IO.Path]::GetFileNameWithoutExtension($exeRel)
    $scriptMode = (Test-Path -LiteralPath (Join-Path $dest 'scripts\play.ps1')) -and ($process -eq 'victory')
    $launchArgs = if ($process -eq 'larp') { 'run "{game}" --execute --console series-s' } else { 'run "{game}"' }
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
        updateRepo = "$owner/$repoName"
        cargoPackage = $manifestRel
        translate = $scriptMode
        warm = $scriptMode
        precompiled = (-not [bool]$manifestRel)
        channel = 'stable'
        console = 'series-s'
    }
    $homeAbs = Join-Path $root $obj.home
    New-Item -ItemType Directory -Force -Path $homeAbs, (Join-Path $homeAbs 'cache'), (Join-Path $homeAbs 'data') | Out-Null
    $script:cfg.builds | Add-Member -NotePropertyName $slug -NotePropertyValue $obj -Force
    Save-Config
    Update-CustomList
    Set-Build $slug
    Add-Log ((T 'msg.customAdded') + " $repoName")
    $ui.TxtCustomUrl.Text = ''
    $ui.TxtCustomStatus.Text = (T 'msg.customAdded')
    if ($manifestRel) {
        Compile-Selected
        Add-Log (T 'msg.customCompile')
    } else {
        Add-Log 'Build custom pronta (exe diretto).'
    }
    if ($process -eq 'larp') { Sync-LarpRuntimeLibs $obj }
}

function Add-CustomZip {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = T 'msg.customZipPick'
    $dlg.Filter = 'ZIP|*.zip|Tutti i file|*.*'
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
    Add-Log "Estraggo la build ZIP: $baseName"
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
        Add-Log ('ZIP: ' + $_.Exception.Message)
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
    $exeRel = ''
    foreach ($rel in @('target\release\victory.exe', 'target\release\larp.exe', 'bin\larp.exe')) {
        if (Test-Path -LiteralPath (Join-Path $dest $rel)) { $exeRel = $rel; break }
    }
    $pkgName = ''
    if ($manifestRel) {
        try {
            $mt = Get-Content -LiteralPath (Join-Path $dest $manifestRel) -Raw
            if ($mt -match '(?m)^\s*name\s*=\s*"([^"]+)"') { $pkgName = $Matches[1] }
        } catch { }
        if (-not $exeRel -and $pkgName) { $exeRel = "target\release\$pkgName.exe" }
    }
    if (-not $exeRel) {
        $cand = Get-ChildItem -LiteralPath $dest -Recurse -File -Filter '*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cand) { $exeRel = $cand.FullName.Substring($dest.Length).TrimStart('\') }
    }
    if (-not $manifestRel -and -not $exeRel) {
        Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
        Show-Notification (T 'app.title') ((T 'msg.customZipInvalid')) 'warning' 8
        return
    }
    if ($manifestRel) {
        $tc = Test-CargoToolchain
        if (-not $tc.Ok) {
            if (-not (Install-Toolchain $tc.Why)) {
                Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
                Add-Log (T 'msg.customToolchainFail')
                return
            }
        }
    }
    $process = if ($exeRel) { [IO.Path]::GetFileNameWithoutExtension($exeRel) } else { 'victory' }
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
        precompiled = (-not [bool]$manifestRel)
        channel = 'stable'
        console = 'series-s'
    }
    $homeAbs = Join-Path $root $obj.home
    New-Item -ItemType Directory -Force -Path $homeAbs, (Join-Path $homeAbs 'cache'), (Join-Path $homeAbs 'data') | Out-Null
    $script:cfg.builds | Add-Member -NotePropertyName $slug -NotePropertyValue $obj -Force
    Save-Config
    Update-CustomList
    Set-Build $slug
    Add-Log ((T 'msg.customAdded') + " $friendly (ZIP)")
    $ui.TxtCustomStatus.Text = (T 'msg.customAdded')
    if ($process -eq 'larp') { Sync-LarpRuntimeLibs $obj }
    if ($manifestRel) {
        Compile-Selected
        Add-Log (T 'msg.customCompile')
    } else {
        Add-Log 'Build custom pronta (da ZIP).'
    }
}

function Select-CustomExe {
    $item = $ui.LstCustomBuilds.SelectedItem
    $id = if ($item -and $item.Tag) { [string]$item.Tag } else { [string]$script:buildId }
    $b = $script:cfg.builds.$id
    if (-not $b -or -not $b.custom) { Add-Log (T 'msg.customNoCustom'); return }
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = T 'msg.customExePick'
    $dlg.Filter = 'Executable|*.exe'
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
    Add-Log ("Build custom: exe impostato a $rel")
}

function Remove-CustomBuild {
    $item = $ui.LstCustomBuilds.SelectedItem
    $id = if ($item -and $item.Tag) { [string]$item.Tag } else { [string]$script:buildId }
    $b = $script:cfg.builds.$id
    if (-not $b -or -not $b.custom) { Add-Log (T 'msg.customNoCustom'); return }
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
    Add-Log ((T 'msg.customDeleted') + " $($b.name)")
    if ($script:buildId -eq $id) { Set-Build 'revictory' } else { Update-CustomList; Update-Status }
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
        Add-Log (T 'settings.saved')
        return $true
    }
    return $false
}
function Select-BcpackPath {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = T 'settings.bcpackPick'
    $dlg.Filter = 'BCPack|*.bct;*.bcpack;*.bin|Tutti i file|*.*'
    if ($script:cfg.bcpackPath -and (Test-Path -LiteralPath ([string]$script:cfg.bcpackPath))) {
        $dlg.InitialDirectory = Split-Path -Parent ([string]$script:cfg.bcpackPath)
    }
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $script:cfg | Add-Member -NotePropertyName bcpackPath -NotePropertyValue $dlg.FileName -Force
        Save-Config
        Update-Status
        Add-Log ((T 'settings.bcpackLabel') + ': ' + $dlg.FileName)
    }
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
    Save-Config
    Update-Status
    Add-Log (T 'settings.saved')
}
function Ensure-GameDir {
    if (Test-GameDir ([string]$script:cfg.gameDir)) { return }
    Add-Log (T 'msg.selectGame')
    Show-Notification (T 'app.title') ((T 'msg.selectGame')) 'info' 5
    if (-not (Select-GameDir)) {
        Show-Page 'settings'
        Add-Log (T 'msg.gameMissing')
    }
}

function Backup-Saves($b) {
    $homePath = Get-HomePath $b
    if (-not $homePath) { return }
    $data = Join-Path $homePath $b.data
    if (-not (Test-Path -LiteralPath $data)) { Add-Log "Salvataggi assenti: $data"; return }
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
    Add-Log ((T 'msg.savesSynced') -f $b.name, $src.name)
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
    $b = $script:cfg.builds.larpcity
    if ($b -and $vendor) {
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
    if ($b) { Set-Build 'larpcity' }
    Update-DefaultBuildList
    Update-Status
    try { Refresh-LaunchOptions } catch { }
    try { Refresh-SaveSummary } catch { }
    $vendorText = if ($vendor) { $vendor.ToUpperInvariant() } else { T 'msg.gpuUnknown' }
    $bcText = if ($bc) { T 'msg.quickSetupBcpackFound' } else { T 'msg.quickSetupBcpackNotSet' }
    Add-Log (("Setup: {0} - GPU {1} - BCPack {2}") -f $b.name, $vendorText, $bcText)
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
    Add-Log ((T 'msg.restoreDone') -f $b.name)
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
        $dlg.Filter = 'ZIP|*.zip|Tutti i file|*.*'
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
        $stText = if ($storageCopied) { 'storage OK' } else { 'storage mancante' }
        Add-Log ("Salvataggi importati in $buildName (profilo $profName, $n file, $stText, slot: $slotText) -> $targetSaves")
        $ui.TxtSavesStatus.Text = (T 'msg.savesImported')
        Update-Status
        $msg = (T 'msg.savesImported') + "`n`nBuild: $buildName`nProfilo: $profName`nFile: $n`n$stText`nSlot: $slotText`n`n$targetSaves"
        if (-not $storageCopied) { $msg += "`n`n" + (T 'msg.savesStorageMissing') }
        if ($storageCopied) { Show-Notification (T 'app.title') ($msg) 'info' 8 }
        else { Show-Notification (T 'app.title') ($msg) 'warning' 12 }
        if ($n -eq 0) { Show-Notification (T 'app.title') ((T 'msg.savesNotFound')) 'warning' 8 }
    } catch {
        Add-Log ((T 'msg.savesImportFail') + $_.Exception.Message)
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
    $dlg.Filter = 'ZIP|*.zip'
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
        Add-Log ((T 'msg.savesExportDone') + $dlg.FileName)
        $ui.TxtSavesStatus.Text = (T 'msg.savesExportDone') + (Split-Path -Leaf $dlg.FileName)
        Show-Notification (T 'app.title') (((T 'msg.savesExportDone') + "`n`n$($dlg.FileName)")) 'info' 5
        try { Start-Process explorer.exe "/select,`"$($dlg.FileName)`"" } catch { }
    } catch {
        Add-Log ((T 'msg.savesExportFail') + $_.Exception.Message)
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

function Get-LatestRelease($b) {
    $repo = [string]$b.updateRepo
    if (-not $repo) { return $null }
    $headers = @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/vnd.github+json' }
    $filter = [string]$b.assetFilter
    $hasAsset = {
        param($rel)
        if (-not $filter) { return $true }
        return (@($rel.assets | Where-Object { Test-ReleaseAssetName $_.name $b }).Count -gt 0)
    }
    if ([string]$b.channel -eq 'pre') {
        $rels = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases?per_page=30" -Headers $headers -TimeoutSec 20
        $cands = @($rels | Where-Object {
            if ($_.draft) { return $false }
            $isLinux = ([string]$_.tag_name -match 'linux|proton') -or ([string]$_.name -match 'linux|proton')
            if (-not $isLinux) {
                $zips = @($_.assets | Where-Object { $_.name -match '\.zip$' })
                if ($zips.Count -gt 0 -and @($zips | Where-Object { $_.name -notmatch 'linux|proton' }).Count -eq 0) { $isLinux = $true }
            }
            if ($isLinux) { return $false }
            return (& $hasAsset $_)
        })
        if ($cands.Count -eq 0) { $cands = @($rels | Where-Object { -not $_.draft -and (& $hasAsset $_) }) }
        $preOnly = @($cands | Where-Object { $_.prerelease })
        if ($preOnly.Count -gt 0) { $cands = $preOnly }
        return ($cands | Sort-Object { [datetime]$_.published_at } -Descending | Select-Object -First 1)
    }
    $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/latest" -Headers $headers -TimeoutSec 20
    if ($rel -and (& $hasAsset $rel)) { return $rel }
    if ($filter) {
        $rels = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases?per_page=30" -Headers $headers -TimeoutSec 20
        $cands = @($rels | Where-Object { -not $_.draft -and -not $_.prerelease -and (& $hasAsset $_) })
        return ($cands | Sort-Object { [datetime]$_.published_at } -Descending | Select-Object -First 1)
    }
    return $rel
}

function Get-ReleaseList($b) {
    $repo = [string]$b.updateRepo
    if (-not $repo) { return @() }
    $chanKey = if ([string]$b.channel -eq 'pre') { 'all' } else { 'stable' }
    $key = $repo + '|' + $chanKey + '|' + [string]$b.assetFilter
    $cached = $script:versionCache[$key]
    if ($cached -and ((Get-Date) - $cached.At).TotalMinutes -lt 10) { return @($cached.Items) }
    $headers = @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/vnd.github+json' }
    $rels = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases?per_page=50" -Headers $headers -TimeoutSec 20
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($rels)) {
        if (-not $r -or $r.draft) { continue }
        if ($chanKey -ne 'all' -and $r.prerelease) { continue }
        $tag = [string]$r.tag_name
        if (-not $tag) { continue }
        if ($tag -match '(?i)linux|proton') { continue }
        if ([string]$b.assetFilter) {
            $ok = $false
            foreach ($a in @($r.assets)) { if (Test-ReleaseAssetName ([string]$a.name) $b) { $ok = $true; break } }
            if (-not $ok) { continue }
        }
        [void]$items.Add([pscustomobject]@{ Tag = $tag; Pre = [bool]$r.prerelease; Date = ([datetime]$r.published_at) })
    }
    $sorted = @($items | Sort-Object Date -Descending)
    $script:versionCache[$key] = @{ At = Get-Date; Items = $sorted }
    return $sorted
}

function Get-ReleaseByTag($b, [string]$tag) {
    if (-not $tag -or -not $b.updateRepo) { return $null }
    $headers = @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/vnd.github+json' }
    return (Invoke-RestMethod -Uri "https://api.github.com/repos/$($b.updateRepo)/releases/tags/$tag" -Headers $headers -TimeoutSec 20)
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
        $cmb.IsEnabled = [bool]$b.updateRepo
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
        if ($b.updateRepo) {
            try { $items = @(Get-ReleaseList $b) } catch { Add-Log ((T 'msg.versionFail') + $_.Exception.Message) }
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
        $cmb.IsEnabled = [bool]$b.updateRepo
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
    Add-Log ((T 'log.version') -f $b.name, $label)
    Update-Status
}

function Check-BuildUpdate($b, [switch]$Fetch, [switch]$Prompt) {
    Add-Log (T 'msg.checking'); Set-Bar 25; Pump
    try {        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rel = Get-LatestRelease $b
        if (-not $rel) { Add-Log 'Nessuna release trovata.'; Set-Bar 0; return }
        $tag = [string]$rel.tag_name
        $url = [string]$rel.html_url
        $pre = if ($rel.prerelease) { ' (pre-release)' } else { '' }
        Add-Log "Ultima release$pre`: $tag"
        if ($Prompt -and $tag -and $url -and -not ($b.precompiled -and $script:buildId -eq 'larp')) {
            $ans = Show-Confirm (T 'app.title') ((T 'confirm.openRelease') -f $tag, $b.name)
            if ($ans -eq 'Yes') { Start-Process $url }
        }
    } catch { Add-Log ("Release check: " + $_.Exception.Message) }
    if ($Fetch -and -not $b.precompiled) {
        if ($git) {
            try {
                if ([string]$b.channel -eq 'pre' -and $tag) {
                    & $git -C (Get-RepoPath $b) fetch --tags --quiet origin 2>$null
                    $headSha = "$(& $git -C (Get-RepoPath $b) rev-parse HEAD 2>$null)".Trim()
                    $tagSha = "$(& $git -C (Get-RepoPath $b) rev-parse "$tag^{commit}" 2>$null)".Trim()
                    if ($headSha -and $tagSha -and $headSha -ne $tagSha) { Add-Log "Upstream: release $tag disponibile." }
                    elseif ($tagSha) { Add-Log "Upstream: gia' al tag $tag." }
                    else { Add-Log "Upstream: tag $tag non trovato in locale." }
                } else {
                    & $git -C (Get-RepoPath $b) fetch --quiet origin 2>$null
                    $behind = "$(& $git -C (Get-RepoPath $b) rev-list --count 'HEAD..origin/main' 2>$null)".Trim()
                    if ($behind -and [int]$behind -gt 0) { Add-Log "Upstream: $behind commit nuovi su origin/main." } else { Add-Log 'Upstream: nessun commit nuovo.' }
                }
            } catch { Add-Log 'Upstream: fetch non riuscito.' }
        } else { Add-Log 'Upstream: git non disponibile.' }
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
            if ($updated) { Add-Log ((T 'msg.precompiledUpdated') -f $installed, $tag) }
            else {
                Add-Log ((T 'msg.precompiledNew') -f $installed, $tag)
                if ($Prompt -and $b.precompiled -and $script:buildId -eq 'larp') {
                    $ans = Show-Confirm (T 'app.title') ((T 'confirm.larpUpdate') -f $tag, $installed)
                    if ($ans -eq 'Yes') { Install-LarpRuntime }
                }
            }
        } else { Add-Log (T 'msg.precompiled') }
    } else {
        if ($st.Need) { Add-Log ((T 'msg.buildNeed') + ': ' + $st.Why) } else { Add-Log (T 'msg.buildOK') }
    }
    Set-Bar 0; Pump
}

function Start-SelectedGame {
    $b = Get-Build
    if (-not (Test-GameDir ([string]$script:cfg.gameDir))) {
        Ensure-GameDir
        if (-not (Test-GameDir ([string]$script:cfg.gameDir))) { return }
    }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Add-Log (T 'msg.gameOpen'); return }
    Sync-SavesFromSource $b
    Backup-Saves $b
    $bcpack = [string]$script:cfg.bcpackPath
    if ($bcpack -and (Test-Path -LiteralPath $bcpack)) {
        $env:VICTORY_BCPACK_TABLES = $bcpack
    } else {
        Remove-Item Env:VICTORY_BCPACK_TABLES -ErrorAction SilentlyContinue
        if ([string]$b.installer -eq 'bogdy') {
            Show-Notification (T 'app.title') (T 'msg.bcpackMissing') 'warning' 12
        }
    }
    Check-BuildUpdate $b
    $telProc = [string]$b.process
    if ($telProc -and ($script:cfg.telemetryEnabled -ne $false) -and ($b.custom -or $b.telemetry -or $telProc -eq 'larp' -or $telProc -like 'victory*')) {
        $tel = Join-Path $root 'TELEMETRY.ps1'
        if (Test-Path -LiteralPath $tel) {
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
            $argLine = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$tel`" -ProcessName $telProc"
            if ($settingsPath) { $argLine += " -SettingsPath `"$settingsPath`"" }
            if ($logPath) { $argLine += " -LogPath `"$logPath`"" }
            $argLine += " -Position `"$($script:cfg.telemetryPosition)`" -Scale $([double]$script:cfg.telemetryScale)"
            Start-Process powershell -ArgumentList $argLine -WindowStyle Hidden
        }
    }
    if ($b.custom -or $b.envData) {
        # Le build custom/exe non passano dallo script: forziamo qui
        # le stesse cartelle dati/cache usate dall'importatore dei salvataggi.
        $homePath = Get-HomePath $b
        if ($homePath) {
            $dataDir = Join-Path $homePath $b.data
            $cacheDir = Join-Path $homePath $b.cache
            New-Item -ItemType Directory -Force -Path $dataDir, $cacheDir | Out-Null
            $repoData = Join-Path (Get-RepoPath $b) 'data'
            if ((Test-Path -LiteralPath $repoData) -and -not (Get-ChildItem -LiteralPath $dataDir -Force -ErrorAction SilentlyContinue)) {
                try {
                    Copy-Item -Path (Join-Path $repoData '*') -Destination $dataDir -Recurse -Force -ErrorAction SilentlyContinue
                    Add-Log "Migrati salvataggi esistenti da $repoData a $dataDir"
                } catch { }
            }
            $env:VICTORY_GAME_DIR = [string]$script:cfg.gameDir
            $env:VICTORY_DATA_DIR = $dataDir
            $env:VICTORY_CACHE_DIR = $cacheDir
            $env:VICTORY_CONFIG = Join-Path $homePath 'victory.toml'
            $env:VICTORY_REPO_DIR = (Get-RepoPath $b)
            $env:VICTORY_HOME_DIR = $homePath
            $env:LARP_DATA_DIR = $dataDir
            $env:LARP_CACHE_DIR = $cacheDir
            if ($b.process -eq 'larp') {
                Sync-LarpRuntimeLibs $b
                $exeDir = Split-Path -Parent (Get-ExePath $b)
                if (Test-Path -LiteralPath (Join-Path $exeDir 'fsr')) { $env:LARP_FSR_PATH = Join-Path $exeDir 'fsr' }
                if (Test-Path -LiteralPath (Join-Path $exeDir 'dlss')) { $env:LARP_DLSS_PATH = Join-Path $exeDir 'dlss' }
            }
        }
    }
    Apply-LarpLaunchOptions $b
    $optEnv = Get-LaunchEnvMap $b
    foreach ($ek in $optEnv.Keys) {
        if ($null -eq $optEnv[$ek]) { Remove-Item -Path ("Env:" + $ek) -ErrorAction SilentlyContinue }
        else { Set-Item -Path ("Env:" + $ek) -Value ([string]$optEnv[$ek]) }
    }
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
        if (-not (Test-Path -LiteralPath $script)) { Add-Log "Script assente: $script"; return }
        $env:VICTORY_GAME_DIR = [string]$script:cfg.gameDir
        $env:VICTORY_REPO_DIR = (Get-RepoPath $b)
        $env:VICTORY_HOME_DIR = (Get-HomePath $b)
        Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -NoBackup -NoUpdateCheck -BuildId $script:buildId -Console $console" -WindowStyle Hidden
        Add-Log "Avvio $($b.name) ($console)..."
    } elseif ($b.launchMode -eq 'exe') {
        $exe = Get-ExePath $b
        if (-not (Test-Path -LiteralPath $exe)) { Add-Log ("Exe assente: " + $exe); return }
        $gameExe = Join-Path ([string]$script:cfg.gameDir) 'game_scarlett_master.exe'
        $argLine = [string]$b.launchArgs
        $extra = Get-ExtraLaunchArgs $b
        if ($extra) {
            $argLine = (($argLine + ' ' + $extra).Trim())
        }
        if ($argLine) {
            $argLine = $argLine.Replace('{game}', $gameExe).Replace('{gameDir}', [string]$script:cfg.gameDir).Replace('{repo}', (Get-RepoPath $b))
        }
        if (@('larp', 'victory') -contains [string]$b.process) {
            if ($argLine -match '--console\s+\S+') {
                $argLine = $argLine -replace '--console\s+\S+', "--console $console"
            } elseif ($argLine -match '^\s*run\b') {
                $argLine = [regex]::Replace($argLine, '^(\s*run)\b', ('$1' + ' --console ' + $console))
            }
        }
        if ($argLine) {
            Start-Process -FilePath $exe -ArgumentList $argLine -WorkingDirectory (Get-RepoPath $b)
        } else {
            Start-Process -FilePath $exe -WorkingDirectory (Get-RepoPath $b)
        }
        Add-Log "Avvio $($b.name) ($console)..."
    } else {
        $rt = Get-RuntimePath $b
        $launchFile = [string]$b.launchScript
        if ($console -eq 'series-x' -and (Test-Path -LiteralPath (Join-Path $rt 'series-x.cmd'))) {
            $launchFile = 'series-x.cmd'
        } elseif ($console -eq 'series-x') {
            Add-Log "series-x.cmd assente: uso la modalita' Series S."
        }
        $gd = Join-Path $rt 'game-dir.txt'
        $gdNow = if (Test-Path -LiteralPath $gd) { (Get-Content -LiteralPath $gd -TotalCount 1) } else { '' }
        if ($gdNow -ne [string]$script:cfg.gameDir) {
            New-Item -ItemType Directory -Force -Path $rt | Out-Null
            Set-Content -LiteralPath $gd -Value ([string]$script:cfg.gameDir) -Encoding ASCII
        }
        if ($b.forceFsr31) { Add-Log 'LARP: FSR 3.1 forzato (LARP_FSR_VERSION=3).' }
        $launchPs = Join-Path $rt 'bin\launch.ps1'
        if (Test-Path -LiteralPath $launchPs) {
            # Avvio diretto: niente finestra cmd e niente "pause" del pacchetto.
            $psArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$launchPs`""
            if ($console -eq 'series-s') { $psArgs += ' -SeriesS' }
            $introDef = Get-LaunchOptionDefs $b | Where-Object { [string]$_.id -eq 'intro' } | Select-Object -First 1
            if ($introDef -and (Get-LaunchOptionState $b $introDef).Enabled) { $psArgs += ' -Intro' }
            Start-Process powershell -ArgumentList $psArgs -WorkingDirectory $rt -WindowStyle Hidden
        } else {
            $cmd = Join-Path $rt $launchFile
            if (-not (Test-Path -LiteralPath $cmd)) { Add-Log (T 'msg.larpMissing'); Show-Notification (T 'app.title') ((T 'msg.larpMissing')) 'warning' 8; return }
            Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', "`"$cmd`"" -WorkingDirectory $rt -WindowStyle Hidden
        }
        Add-Log "Avvio $($b.name) ($console)..."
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
    Add-Log ((T 'msg.cacheCleared') + " $([Math]::Round($freed/1MB,0)) MB")
    $script:cacheSizeCache.Clear()
    Update-Status
}

function Rebuild-Selected {
    $b = Get-Build
    if ($b.launchMode -ne 'script') { Add-Log (T 'msg.notForBuild'); return }
    $run = Join-Path $root 'RUN-REVICTORY.ps1'
    $bid = $script:buildId
    $con = if ([string]$b.console -eq 'series-x') { 'series-x' } else { 'series-s' }
    $cmd = "& '$run' -Mode translate -BuildId '$bid' -Console '$con'; & '$run' -Mode warm -WarmAll -BuildId '$bid' -Console '$con'"
    Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -NoExit -Command `"$cmd`""
    Add-Log "Rigenerazione avviata (translate + warm, $con)."
}

function Compile-Selected {
    $b = Get-Build
    if ($b.precompiled) { Add-Log (T 'msg.precompiled'); return }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Show-Notification (T 'app.title') (T 'msg.closeGameFirst') 'warning' 8; return }
    if ($script:buildProc -and -not $script:buildProc.HasExited) { Add-Log 'Compilazione gia in corso.'; return }
    $manifest = Get-ManifestPath $b
    if (-not (Test-Path -LiteralPath $manifest)) { Add-Log 'Cargo.toml assente: build non compilabile automaticamente.'; return }
    $homePath = Get-HomePath $b
    if (-not $homePath) { $homePath = $root }
    $logFile = Join-Path $homePath ('build-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
    $script:buildLog = $logFile
    $script:buildLogLines = 0
    $script:buildIdRunning = $script:buildId
    Add-Log (T 'msg.compiling')
    Set-Bar 5; Pump
    $cmd = "& '$cargo' build --release --manifest-path '$manifest' *> '$logFile'; exit `$LASTEXITCODE"
    $script:buildProc = Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command `"$cmd`"" -PassThru -WindowStyle Hidden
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
        Add-Log "Build custom: checkout tag $tag."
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
        Add-Log "Build custom: sorgente del tag $tag scaricato (ZIP)."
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

function Update-PrecompiledCustom($b, [string]$tagOverride = '') {
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Add-Log (T 'msg.closeGameFirst'); return }
    $chan = if ([string]$b.channel -eq 'pre') { 'pre-release/RC' } else { 'stabile' }
    Add-Log "Aggiorno $($b.name) dal canale $chan..."
    $zip = ''
    $stage = ''
    try {
        $rel = $null
        if ($tagOverride) {
            $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$($b.updateRepo)/releases/tags/$tagOverride" -Headers @{ 'User-Agent' = 'Spectre-Launcher-VI'; 'Accept' = 'application/vnd.github+json' } -TimeoutSec 20
        } else {
            $rel = Get-TargetRelease $b
        }
        if (-not $rel) { throw 'nessuna release trovata' }
        $tag = if ($tagOverride) { $tagOverride } else { [string]$rel.tag_name }
        $asset = $rel.assets | Where-Object { $_.name -match '\.zip$' -and $_.name -notmatch 'linux|proton' } |
            Sort-Object @{Expression={ if ($_.name -match 'FULL') { 0 } else { 1 } }}, @{Expression={ -$_.size }} | Select-Object -First 1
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
                if (Test-Path -LiteralPath $t) { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
                Copy-Item -LiteralPath $src.FullName -Destination $t -Recurse -Force
            }
        }
        $bi = Get-BuildInfoPath $b
        if ($bi) { @("tag=$tag", "updated=$((Get-Date).ToString('o'))") | Set-Content -LiteralPath $bi -Encoding ASCII }
        Add-Log "Build custom aggiornata a $tag ($($cand.Name))."
        Update-Status
    } catch {
        Add-Log ('Update custom: ' + $_.Exception.Message)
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
    if ($text -match 'github\.com/([^/]+)/([^/]+)/releases/tag/([^/?#]+)') {
        $owner = $Matches[1]; $repoName = $Matches[2]; $tag = $Matches[3]
    } elseif ($text -match 'github\.com/([^/]+)/([^/]+)/releases/download/([^/?#]+)/') {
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
        Add-Log "Installo la release/tag $tag per $($b.name)..."
        if ($b.precompiled) {
            Update-PrecompiledCustom $b $tag
            Add-Log "Release $tag installata (build precompilata)."
        } else {
            Set-CustomSourceTag $b $tag
            Compile-Selected
            Add-Log "Release $tag impostata; compilazione avviata."
        }
        $ui.TxtReleaseUrl.Text = ''
        Update-Status
    } catch {
        Add-Log ((T 'msg.releaseInstallFail') + $_.Exception.Message)
        Show-Notification (T 'app.title') (((T 'msg.releaseInstallFail') + $_.Exception.Message)) 'error' 10
    }
}

function Install-BogdyBuild($b) {
    if (-not $b) { return }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        Add-Log ((T 'msg.closeForUpdate') -f $b.name)
        Show-Notification (T 'app.title') ((T 'msg.closeForUpdate') -f $b.name) 'warning' 8
        return
    }
    Add-Log "Download $($b.name)..."
    Set-Bar 10; Pump
    $zip = ''
    $stage = ''
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rel = Get-TargetRelease $b
        if (-not $rel) { throw 'nessuna release trovata' }
        $tag = [string]$rel.tag_name
        $zips = @($rel.assets | Where-Object { $_.name -match '\.zip$' })
        if ($b.assetFilter) { $zips = @($zips | Where-Object { Test-ReleaseAssetName $_.name $b }) }
        $asset = $zips | Sort-Object { -$_.size } | Select-Object -First 1
        $exeAsset = $rel.assets | Where-Object { $_.name -match '(?i)victory.*\.exe$' } | Select-Object -First 1
        $dest = Get-RepoPath $b
        New-Item -ItemType Directory -Force -Path $dest | Out-Null
        if ($asset) {
            $zip = Join-Path $env:TEMP ('bogdy-' + [guid]::NewGuid().ToString('N') + '.zip')
            $stage = Join-Path $env:TEMP ('bogdy-' + [guid]::NewGuid().ToString('N'))
            Invoke-DownloadWithProgress $asset.browser_download_url $zip $asset.name (Get-AssetSha $asset)
            Set-Bar 55; Pump
            Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force
            $srcRoot = $stage
            if (-not (Get-ChildItem -LiteralPath $srcRoot -File -Filter 'victory*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1)) {
                $sub = Get-ChildItem -LiteralPath $stage -Directory -ErrorAction SilentlyContinue |
                    Where-Object { Get-ChildItem -LiteralPath $_.FullName -File -Filter 'victory*.exe' -ErrorAction SilentlyContinue | Select-Object -First 1 } |
                    Select-Object -First 1
                if ($sub) { $srcRoot = $sub.FullName }
            }
            $preserve = @('data', 'cache', 'logs', 'backups', 'victory.toml')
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
            $target = Join-Path $dest 'victory-amd.exe'
            Invoke-DownloadWithProgress $exeAsset.browser_download_url $target $exeAsset.name (Get-AssetSha $exeAsset)
        } else {
            throw 'nessun asset ZIP o EXE nella release'
        }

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
        Add-Log "$($b.name) aggiornato: $tag ($relExe)"
        Update-Status
        Show-Notification (T 'app.title') ((T 'msg.bogdyUpdated') -f $b.name, $tag) 'info' 8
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
    if ($b.precompiled) {
        if ([string]$b.installer -eq 'larpamd' -or $script:buildId -eq 'larp') { Install-LarpRuntime $b }
        elseif ([string]$b.installer -eq 'larpcity') { Install-LarpRuntime $b }
        elseif ([string]$b.installer -eq 'bogdy') { Install-BogdyBuild $b }
        elseif ($b.custom) { Update-PrecompiledCustom $b }
        else { Add-Log (T 'msg.precompiled') }
        return
    }
    if ($b.custom) {
        if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Add-Log (T 'msg.closeGameFirst'); return }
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
                    if ($LASTEXITCODE -eq 0) { Add-Log "Build custom aggiornata al tag $tag." }
                    else { Add-Log "Checkout tag $tag non riuscito: uso il branch."; & $git -C $repo pull --ff-only 2>&1 | Out-Null }
                } else {
                    & $git -C $repo remote set-head origin -a 2>&1 | Out-Null
                    $def = "$(& $git -C $repo symbolic-ref --short refs/remotes/origin/HEAD 2>$null)".Trim()
                    if ($def -like 'origin/*') { & $git -C $repo checkout --force ($def.Substring(7)) 2>&1 | Out-Null }
                    else { & $git -C $repo checkout --force main 2>&1 | Out-Null }
                    & $git -C $repo pull --ff-only 2>&1 | Out-Null
                    Add-Log 'Build custom: sorgente aggiornato (branch).'
                }
            } catch { Add-Log ('git update: ' + $_.Exception.Message) }
        } elseif ($b.repoUrl) {
            Add-Log (T 'msg.customZipUpdate')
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
                Add-Log "Build custom: sorgente aggiornato (ZIP$tagText)."
            } catch { Add-Log ((T 'msg.customCloneFail') + $_.Exception.Message) }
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
        if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Add-Log (T 'msg.closeGameFirst'); return }
        $ans = Show-Confirm (T 'app.title') ((T 'confirm.prepare') -f $b.name)
        if ($ans -ne 'Yes') { return }
        $script:updateStatusPath = Join-Path (Get-HomePath $b) 'update-status.txt'
        if (Test-Path -LiteralPath $script:updateStatusPath) { Remove-Item -LiteralPath $script:updateStatusPath -Force -ErrorAction SilentlyContinue }
        $script:lastUpdateMsg = ''
        $script:updateRunning = $true
        $tagArg = ''
        if ([string]$b.version) { $tagArg = ' -Tag "' + ([string]$b.version).Replace('"', '') + '"' }
        $script:updateProc = Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$root\UPDATE-SOURCE.ps1`" -ProgressFile `"$script:updateStatusPath`" -NoPause$tagArg" -PassThru -WindowStyle Hidden
        $script:updateTimer.Start()
        Add-Log 'Aggiorna & Prepara: avviato.'
    } else {
        if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) { Add-Log (T 'msg.closeGameFirst'); return }
        Add-Log 'LARP: aggiorno il sorgente e ricompilo.'
        $repo = Get-RepoPath $b
        if ($git) {
            try {
                & $git -C $repo fetch origin 2>&1 | Out-Null
                & $git -C $repo checkout -B larp-latest origin/main 2>&1 | Out-Null
            } catch { Add-Log ('git: ' + $_.Exception.Message) }
        } else { Add-Log 'LARP: git non disponibile, uso il sorgente presente.' }
        Compile-Selected
    }
}

function Apply-Defender {
    Add-Log 'Richiesta esclusioni Defender (UAC)...'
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
    } catch { Add-Log ('Esclusioni annullate/errore: ' + $_.Exception.Message) }
}

function Close-SelectedGame {
    $b = Get-Build
    $p = Get-Process -Name $b.process -ErrorAction SilentlyContinue
    if (-not $p) { Add-Log (T 'msg.gameClosed'); return }
    if ($b.launchMode -eq 'script' -and $b.closeScript) {
        $s = Join-Path $root $b.closeScript
        if (Test-Path -LiteralPath $s) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$s`"" -WindowStyle Hidden; return }
    }
    # LARP writes its pipeline cache while closing: never force-kill it.
    foreach ($x in $p) { try { $x.CloseMainWindow() | Out-Null } catch { } }
    Start-Sleep -Seconds 3
    $still = Get-Process -Name $b.process -ErrorAction SilentlyContinue
    if ($still) {
        Add-Log (T 'msg.larpClose')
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
        Add-Log ((T 'launcher.diagnosticsDone') -f $zip)
        Show-Notification (T 'app.title') ((T 'launcher.diagnosticsDone') -f $zip) 'success' 10
    } catch {
        Show-Notification (T 'app.title') ((T 'launcher.diagnosticsDesc') + ' ' + $_.Exception.Message) 'error' 10
    } finally {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Install-LarpRuntime($b = $null) {
    if (-not $b) { $b = $script:cfg.builds.larp }
    if (-not $b) { Add-Log 'Build LARP non configurata.'; return }
    if (Get-Process -Name $b.process -ErrorAction SilentlyContinue) {
        Add-Log ((T 'msg.closeForRuntime') -f $b.name)
        Show-Notification (T 'app.title') ((T 'msg.closeForRuntime') -f $b.name) 'warning' 8
        return
    }
    Add-Log "Download runtime $($b.name)..."
    Set-Bar 10; Pump
    $tmp = ''
    $stage = ''
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rel = Get-TargetRelease $b
        if (-not $rel) { throw 'nessuna release trovata' }
        $tag = [string]$rel.tag_name
        $assets = @($rel.assets | Where-Object { $_.name -match '\.zip$' -and $_.name -notmatch 'linux|proton' })
        if ($b.assetFilter) { $assets = @($assets | Where-Object { Test-ReleaseAssetName $_.name $b }) }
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
                Get-ChildItem -LiteralPath $_.FullName -Force | ForEach-Object {
                    if ($keepLaunch -and $_.Name -ieq 'launch.ps1') { return }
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
        Add-Log "Runtime $($b.name) aggiornato: $tag ($rt)"
        Add-Log "Backup configurazioni precedenti: $bk"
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
    if (-not (Test-Path -LiteralPath $script)) { Add-Log 'PATCH-PAGEFILE.ps1 assente.'; return }
    Add-Log 'Patch paging: richiesta admin...'
    try {
        Start-Process powershell -Verb RunAs -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$script`""
        Add-Log (T 'msg.pagingApplied')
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
    Add-Log ((T 'launcher.downloading') -f $info.Version)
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
        Add-Log (T 'launcher.ready')
        Show-Notification (T 'launcher.title') (T 'launcher.ready') 'success' 4
        Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$updater`" -Root `"$root`" -Stage `"$stage`" -Version `"$($info.Version)`" -WaitPid $PID" -WindowStyle Hidden
        Start-Sleep -Milliseconds 600
        $win.Close()
    } catch {
        Add-Log ((T 'launcher.updateFail') + $_.Exception.Message)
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
        Add-Log ((T 'launcher.updateFail') + $info.Error)
        Show-Notification (T 'launcher.title') ((T 'launcher.updateFail') + $info.Error) 'error' 10
        return
    }
    $new = [string]$info.Version
    if ($new -and (Test-NewerVersion $new ([string]$script:cfg.launcherVersion))) {
        Add-Log ((T 'msg.launcherAvailable') + " $new")
        $script:pendingLauncherUpdate = $info
        Show-Notification (T 'launcher.title') ("Launcher $new disponibile (attuale $($script:cfg.launcherVersion)).") 'info' 20 (T 'launcher.updateNow') { Start-LauncherUpdate $script:pendingLauncherUpdate }
    } else {
        Add-Log (T 'msg.launcherUpToDate')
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
        if ($res.Version -and (Test-NewerVersion $res.Version ([string]$script:cfg.launcherVersion))) {            Add-Log ((T 'msg.launcherAvailable') + " $($res.Version)")
            $script:pendingLauncherUpdate = $res
            Show-Notification (T 'launcher.title') ("Launcher $($res.Version) disponibile (attuale $($script:cfg.launcherVersion)).") 'info' 20 (T 'launcher.updateNow') { Start-LauncherUpdate $script:pendingLauncherUpdate }
        }
    })
    $script:autoUpdateTimer.Start()
}

function Start-AutoBuildUpdateCheck {
    if ($script:autoBuildJob) { return }
    $b = Get-Build
    if (-not $b -or -not $b.precompiled -or -not $b.updateRepo) { return }
    if (-not (Test-Path -LiteralPath (Get-ExePath $b))) { return }
    if ([string]$b.version) { return }
    $script:autoBuildId = [string]$script:buildId
    $script:autoBuildName = [string]$b.name
    $repo = [string]$b.updateRepo
    $chan = if ([string]$b.channel -eq 'pre') { 'pre' } else { 'stable' }
    $filter = [string]$b.assetFilter
    try {
        $script:autoBuildJob = Start-Job -ScriptBlock {
            param($repo, $chan, $filter)
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                $h = @{ 'User-Agent'='Spectre-Launcher-VI'; 'Accept'='application/vnd.github+json' }
                $hasAsset = {
                    param($rel)
                    if (-not $filter) { return $true }
                    if ($filter -eq 'windows-nvidia') {
                        return (@($rel.assets | Where-Object { $_.name -match 'windows' -and $_.name -notmatch 'amd|arc|linux|proton' }).Count -gt 0)
                    }
                    return (@($rel.assets | Where-Object { $_.name -match [regex]::Escape($filter) }).Count -gt 0)
                }
                if ($chan -eq 'pre') {
                    $rels = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases?per_page=30" -Headers $h -TimeoutSec 20
                    $cands = @($rels | Where-Object { -not $_.draft -and (& $hasAsset $_) })
                    $pre = @($cands | Where-Object { $_.prerelease })
                    if ($pre.Count -gt 0) { $cands = $pre }
                    $rel = $cands | Sort-Object { [datetime]$_.published_at } -Descending | Select-Object -First 1
                } else {
                    $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/latest" -Headers $h -TimeoutSec 20
                    if (-not (& $hasAsset $rel)) {
                        $rels = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases?per_page=30" -Headers $h -TimeoutSec 20
                        $cands = @($rels | Where-Object { -not $_.draft -and -not $_.prerelease -and (& $hasAsset $_) })
                        $rel = $cands | Sort-Object { [datetime]$_.published_at } -Descending | Select-Object -First 1
                    }
                }
                [pscustomobject]@{ Tag = [string]$rel.tag_name; Error = '' }
            } catch {
                [pscustomobject]@{ Tag = ''; Error = $_.Exception.Message }
            }
        } -ArgumentList $repo, $chan, $filter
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
            try { Add-Log ('Timer autoBuild: ' + $_.Exception.Message) } catch { }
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
            Add-Log (T 'msg.compileDone')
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
            if ($b -and $b.custom -and $b.process -eq 'larp') { Sync-LarpRuntimeLibs $b }
        } else { Add-Log ((T 'msg.compileFail') + " ($code)") }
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
        Add-Log ('Aggiorna & Prepara: processo terminato (' + $script:updateProc.ExitCode + ').')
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
        Add-Log ('Trascinamento finestra: ' + $_.Exception.Message)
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
        Add-Log ('Trascinamento finestra: ' + $_.Exception.Message)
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
$ui.BtnNavSaves.Add_Click({ Show-Page 'saves' })
$ui.BtnNavUpdates.Add_Click({ Show-Page 'updates' })
$ui.BtnNavPipes.Add_Click({ Show-Page 'pipes' })
$ui.BtnNavPatch.Add_Click({ Show-Page 'patch' })
$ui.BtnNavLauncher.Add_Click({ Show-Page 'launcher' })
$ui.BtnPlay.Add_Click({ Start-SelectedGame })
$ui.BtnQuickSetup.Add_Click({ Start-QuickSetup })
$ui.BtnClose.Add_Click({ Close-SelectedGame })
$ui.LstDefaultBuilds.Add_SelectionChanged({ $it = $ui.LstDefaultBuilds.SelectedItem; if ($it -and $it.Tag -and ([string]$it.Tag -ne [string]$script:buildId)) { Set-Build ([string]$it.Tag) } })
$ui.BtnBuildCheck.Add_Click({ Prepare-Selected })
$ui.BtnBuildCompile.Add_Click({ Compile-Selected })
$ui.BtnBuildFolder.Add_Click({ Open-BuildFolder })
$ui.BtnBuildInstall.Add_Click({ Prepare-Selected })
$ui.BtnManageCustom.Add_Click({ Show-Page 'custom'; Update-CustomList })
$ui.BtnLaunchOptionsSave.Add_Click({ Save-LaunchOptions })
$ui.BtnLaunchOptionsReset.Add_Click({ Reset-LaunchOptions })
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
        Add-Log ("Avvio $($b.name): $cn")
    }
})
$ui.BtnInstallRelease.Add_Click({ Install-ReleaseFromLink })
$ui.BtnSaveImport.Add_Click({ Import-Saves })
$ui.BtnSaveExport.Add_Click({ Export-Saves })
$ui.BtnRestoreBackup.Add_Click({ Restore-SavesBackup })
$ui.BtnSaveFolder.Add_Click({ Open-SavesFolder })
$ui.LstCustomBuilds.Add_SelectionChanged({ $it = $ui.LstCustomBuilds.SelectedItem; if ($it -and $it.Tag -and ([string]$it.Tag -ne [string]$script:buildId)) { Set-Build ([string]$it.Tag) } })
$ui.BtnCheckUpdates.Add_Click({ Check-BuildUpdate (Get-Build) -Fetch -Prompt })
$ui.BtnUpdateAll.Add_Click({ Prepare-Selected })
$ui.BtnBackup.Add_Click({ Add-Log 'Backup salvataggi...'; Set-Bar 30; Pump; Backup-Saves (Get-Build); Set-Bar 100; Add-Log (T 'msg.backupDone'); Update-Status; Start-Sleep -Milliseconds 400; Set-Bar 0 })
$ui.BtnTranslate.Add_Click({ $b = Get-Build; if ($b.launchMode -ne 'script') { Add-Log (T 'msg.notForBuild'); return }; $run = Join-Path $root 'RUN-REVICTORY.ps1'; $con = if ([string]$b.console -eq 'series-x') { 'series-x' } else { 'series-s' }; Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -NoExit -Command `"& '$run' -Mode translate -BuildId '$($script:buildId)' -Console '$con'`"" })
$ui.BtnWarm.Add_Click({ $b = Get-Build; if ($b.launchMode -ne 'script') { Add-Log (T 'msg.notForBuild'); return }; $run = Join-Path $root 'RUN-REVICTORY.ps1'; $con = if ([string]$b.console -eq 'series-x') { 'series-x' } else { 'series-s' }; Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -NoExit -Command `"& '$run' -Mode warm -WarmAll -BuildId '$($script:buildId)' -Console '$con'`"" })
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
$ui.BtnSettingsUpdate.Add_Click({ Check-LauncherUpdate })
$ui.BtnLangIt.Add_Click({ Apply-Language 'it' })
$ui.BtnLangEn.Add_Click({ Apply-Language 'en' })

# Init
Update-BuildButtons
Update-DefaultBuildList
Update-CustomList
try { Set-SaveAvatars } catch { }
Update-Splash 60 'Carico build...'
Apply-Language $script:lang
Update-Splash 75 'Carico impostazioni...'
Show-Page 'home'
Update-Status
Update-Splash 90 'Quasi pronto...'
try { Refresh-LaunchOptions } catch { }
Add-Log 'Spectre Launcher VI v2 pronto.'
Add-Log ("Build: " + (Get-Build).name)
Reset-CrashWatch
Update-CrashMonitor

$statusTimer = New-Object System.Windows.Threading.DispatcherTimer
$statusTimer.Interval = [TimeSpan]::FromSeconds(2)
$statusTimer.Add_Tick({
    $script:lastTimer = 'status'
    try {
        if (-not $script:dragging) { Update-Status; Update-CrashMonitor }
    } catch {
        try { Add-Log ('Timer stato: ' + $_.Exception.Message) } catch { }
    }
})
$statusTimer.Start()

$win.Add_KeyDown({
    param($sender, $e)
    if ($e.Key -eq 'F5') { Check-LauncherUpdate; $e.Handled = $true }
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
            Add-Log ('Errore interno gestito: ' + $e.Exception.Message)
        }
    } catch { }
    $e.Handled = $true
})

$win.Add_Loaded({
    try { $win.Activate() | Out-Null; $win.Topmost = $true; $win.Topmost = $false; $win.Focus() | Out-Null } catch { }
    Ensure-GameDir
    try { Start-AutoUpdateCheck } catch { }
    try { Start-AutoBuildUpdateCheck } catch { }
})

if ($Test) {
    $script:testTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:testTimer.Interval = [TimeSpan]::FromSeconds(3)
    $script:testTimer.Add_Tick({ $script:testTimer.Stop(); $win.Close() })
    $script:testTimer.Start()
}
Update-Splash 100 'Pronto'
Start-Sleep -Milliseconds 350
Close-Splash
[void]$win.ShowDialog()



