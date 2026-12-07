# VIctory - chiusura sicura (build console: non esiste "Esci sul desktop")
# 1) prova WM_CLOSE / SC_CLOSE;
# 2) se il gioco non risponde, chiede conferma e chiude solo dopo il salvataggio.
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class VW {
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
}
"@

$p = Get-Process victory -ErrorAction SilentlyContinue
if (-not $p) { exit 0 }

# 1) WM_CLOSE
$null = $p.CloseMainWindow()
for ($i = 0; $i -lt 8; $i++) {
    Start-Sleep -Seconds 1
    if (-not (Get-Process victory -ErrorAction SilentlyContinue)) { exit 0 }
}

# 2) SC_CLOSE (come Alt+F4) sulla finestra del gioco
$p = Get-Process victory -ErrorAction SilentlyContinue
if ($p -and $p.MainWindowHandle -ne 0) {
    [VW]::PostMessage($p.MainWindowHandle, 0x0112, [IntPtr]0xF060, [IntPtr]::Zero) | Out-Null
}
for ($i = 0; $i -lt 10; $i++) {
    Start-Sleep -Seconds 1
    if (-not (Get-Process victory -ErrorAction SilentlyContinue)) { exit 0 }
}

# 3) Il gioco non si chiude da solo: chiedi conferma, poi termina.
$p = Get-Process victory -ErrorAction SilentlyContinue
if (-not $p) { exit 0 }

Add-Type -AssemblyName PresentationFramework
$answer = [System.Windows.MessageBox]::Show(
    "Questa e' una build console: non ha 'Esci sul desktop'.`n`nAssicurati che il gioco abbia SALVATO (autosave o salvataggio manuale), poi premi SI per chiudere.`n`nLa cache delle pipeline e' gia' salvata (delta automatico ogni 20 s).",
    'VIctory - chiudere il gioco?',
    [System.Windows.MessageBoxButton]::YesNo,
    [System.Windows.MessageBoxImage]::Question)

if ($answer -eq [System.Windows.MessageBoxResult]::Yes) {
    Get-Process victory -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}
