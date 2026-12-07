param(
    [int]$SizeMB = 0
)

$ErrorActionPreference = 'Stop'

function Test-Admin {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )
}

if (-not (Test-Admin)) {
    $args = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -SizeMB $SizeMB"
    Start-Process powershell -Verb RunAs -ArgumentList $args | Out-Null
    exit 0
}

$key = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$os = Get-CimInstance Win32_OperatingSystem
$virtualGB = [math]::Round($os.TotalVirtualMemorySize / 1MB)
$freeCommitGB = [math]::Round($os.FreeVirtualMemory / 1MB)

if ($SizeMB -le 0) {
    if ($ramGB -ge 24) { $SizeMB = 24576 }
    elseif ($ramGB -ge 16) { $SizeMB = 16384 }
    elseif ($ramGB -ge 8) { $SizeMB = 12288 }
    else { $SizeMB = 8192 }
}

$current = (Get-ItemProperty -Path $key -Name 'PagingFiles' -ErrorAction SilentlyContinue).PagingFiles
$line = if ($current) { ($current -join ' ') } else { '' }
$initial = 0
$maximum = 0
if ($line -match '([A-Za-z]:\\[^ ]*)\s+(\d+)\s+(\d+)') {
    $initial = [int]$matches[2]
    $maximum = [int]$matches[3]
}

Write-Output "RAM: $ramGB GB | Commit virtuale: $virtualGB GB (libero $freeCommitGB GB)"
Write-Output "Pagefile attuale: $line"
Write-Output "Pagefile richiesto: $SizeMB MB"

$needed = ($initial -lt $SizeMB) -or ($maximum -lt $SizeMB)
if (-not $needed) {
    Write-Output 'Paging gia sufficiente: nessuna modifica.'
    exit 0
}

$backupDir = Join-Path $PSScriptRoot 'backup'
New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
$backup = Join-Path $backupDir ("pagefile-backup-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.reg')
& reg.exe export 'HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management' $backup /y | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Export del backup non riuscito.' }
Write-Output "Backup esportato: $backup"

$newLine = "C:\pagefile.sys $SizeMB $SizeMB"
Set-ItemProperty -Path $key -Name 'PagingFiles' -Value ([string[]]@($newLine)) -Type MultiString
$new = (Get-ItemProperty -Path $key -Name 'PagingFiles').PagingFiles
Write-Output "Nuovo valore: $($new -join ' | ')"
Write-Output 'RIAVVIA il PC per applicare. Per ripristinare: doppio clic sul file .reg di backup.'
