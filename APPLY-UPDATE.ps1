param(
    [Parameter(Mandatory = $true)][string]$Root,
    [Parameter(Mandatory = $true)][string]$Stage,
    [Parameter(Mandatory = $true)][string]$Version,
    [Alias('Pid')][int]$WaitPid = 0
)
$ErrorActionPreference = 'SilentlyContinue'
$log = Join-Path $env:TEMP 'spectre-update-apply.log'
function Log([string]$m) {
    try { Add-Content -LiteralPath $log -Value ("{0} {1}" -f (Get-Date -Format 'HH:mm:ss'), $m) } catch { }
}

Log "start root=$Root stage=$Stage version=$Version waitpid=$WaitPid"
$uiLang = 'it'
try {
    $cfgLang = Get-Content -LiteralPath (Join-Path $Root 'launcher-config.json') -Raw | ConvertFrom-Json
    if ([string]$cfgLang.language -eq 'en') { $uiLang = 'en' }
} catch { }

# Attende che il launcher vecchio termini (max 60 s).
if ($WaitPid -gt 0) {
    for ($i = 0; $i -lt 120; $i++) {
        if (-not (Get-Process -Id $WaitPid -ErrorAction SilentlyContinue)) { break }
        Start-Sleep -Milliseconds 500
    }
}
Start-Sleep -Milliseconds 400

function Apply-Stage {
    Copy-Item -Path (Join-Path $Stage '*') -Destination $Root -Recurse -Force -ErrorAction Stop
}

$ok = $false
try {
    Apply-Stage
    $ok = $true
    Log 'copy ok'
} catch {
    Log ('copy failed: ' + $_.Exception.Message)
}

if (-not $ok) {
    # Prova con elevazione (cartelle protette, es. Program Files).
    try {
        Log 'trying elevated copy'
        $self = $PSCommandPath
        $args = "-NoProfile -ExecutionPolicy Bypass -File `"$self`" -Root `"$Root`" -Stage `"$Stage`" -Version `"$Version`" -Pid 0"
        Start-Process powershell -Verb RunAs -ArgumentList $args -Wait -ErrorAction Stop
        Log 'elevated attempt finished'
    } catch {
        Log ('elevate failed: ' + $_.Exception.Message)
        try {
            Add-Type -AssemblyName PresentationFramework
            $dlgTitle = if ($uiLang -eq 'en') { 'Spectre Launcher VI - Update' } else { 'Spectre Launcher VI - Aggiornamento' }
            $dlgText = if ($uiLang -eq 'en') {
                "Update failed: the launcher folder is not writable.`n`nRun the launcher as administrator or move it to a user folder, then try again."
            } else {
                "Aggiornamento non riuscito: la cartella del launcher non e' scrivibile.`n`nAvvia il launcher come amministratore o spostalo in una cartella utente, poi riprova."
            }
            [System.Windows.MessageBox]::Show($dlgText, $dlgTitle, 'OK', 'Error') | Out-Null
        } catch { }
    }
    # Se il figlio elevato ha fatto il lavoro, non riavviare due volte.
    exit
}

# Aggiorna la versione nel config e riavvia.
try {
    $cfgPath = Join-Path $Root 'launcher-config.json'
    if (Test-Path -LiteralPath $cfgPath) {
        $cfg = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json
        if ($cfg) {
            $cfg | Add-Member -NotePropertyName launcherVersion -NotePropertyValue $Version -Force
            $cfg | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $cfgPath -Encoding UTF8
        }
    }
} catch { Log ('config failed: ' + $_.Exception.Message) }

Log 'restarting launcher'
$hostExe = Join-Path $Root 'SpectreLauncherVI.exe'
if (Test-Path -LiteralPath $hostExe) {
    Start-Process -FilePath $hostExe
} else {
    $exe = Join-Path $Root 'SpectreLauncherVI.exe'
if (Test-Path -LiteralPath $exe) {
    Start-Process -FilePath $exe -WorkingDirectory $Root
} else {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'powershell.exe'
    $psi.Arguments = "-Sta -NoProfile -ExecutionPolicy Bypass -File `"$Root\Spectre-Launcher-VI-v2.ps1`""
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
    [System.Diagnostics.Process]::Start($psi) | Out-Null
}
}
Remove-Item -LiteralPath $Stage -Recurse -Force -ErrorAction SilentlyContinue
Log 'done'
