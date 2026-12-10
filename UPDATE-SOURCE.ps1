param(
    [string]$ProgressFile = '',
    [switch]$NoPause,
    [string]$Tag = ''
)
$ErrorActionPreference = 'Continue'
$root = 'C:\Users\Ionic\Desktop\VIctory optmizated'
$repo = Join-Path $root 'forks-esterni\ReVIctory'
$home_ = Join-Path $root 'run-revictory'
$cargo = 'C:\Users\Ionic\.cargo\bin\cargo.exe'
$run = Join-Path $root 'RUN-REVICTORY.ps1'
$backupDir = Join-Path $root 'backup'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$patch = Join-Path $backupDir "savequit-$stamp.patch"

function Set-Progress([string]$phase, [int]$percent, [string]$message) {
    $m = $message -replace "`r|`n", ' '
    $text = "phase=$phase`npercent=$percent`nmessage=$m"
    if ($ProgressFile) {
        try { [System.IO.File]::WriteAllText($ProgressFile, $text) } catch { }
    }
    Write-Host ("[{0}] {1}% {2}" -f $phase, $percent, $m)
}
function End-Script { if (-not $NoPause) { Read-Host 'Premi Invio per chiudere' } }

try {
    if (Get-Process victory -ErrorAction SilentlyContinue) {
        Set-Progress 'error' 0 'Il gioco e aperto: chiudilo (Save Pipelines & Quit) e riprova.'
        End-Script; exit 1
    }

    New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
    Set-Progress 'check' 2 'Controllo release GitHub...'
    $branch = "$(git -C $repo rev-parse --abbrev-ref HEAD)".Trim()
    git -C $repo diff --output="$patch"
    if ($LASTEXITCODE -ne 0) { throw 'git diff non riuscito.' }
    if ((Test-Path -LiteralPath $patch) -and (Get-Item -LiteralPath $patch).Length -gt 0) {
        git -C $repo branch "backup-$stamp" HEAD 2>$null | Out-Null
        Set-Progress 'check' 4 "Backup: branch backup-$stamp e patch $patch"
    } else {
        Set-Progress 'check' 4 'Nessuna modifica locale da salvare.'
    }

    git -C $repo fetch --tags --prune 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'git fetch non riuscito.' }
    Set-Progress 'check' 6 'Tag aggiornati.'

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    if ($Tag) {
        $tag = $Tag.Trim()
        Set-Progress 'check' 8 "Release scelta: $tag"
    } else {
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/ReTerryDavis/ReVIctory/releases/latest' -Headers @{ 'User-Agent' = 'Spectre-Luncher-VI' } -TimeoutSec 10 -ErrorAction Stop
        $tag = [string]$rel.tag_name
        Set-Progress 'check' 8 "Ultima release: $tag"
    }
    if (-not $tag) { throw 'Nessuna release trovata su GitHub.' }

    $currentTag = "$(git -C $repo describe --tags --exact-match HEAD 2>$null)".Trim()
    $headNow = "$(git -C $repo rev-parse HEAD)".Trim()
    $exe = Join-Path $repo 'target\release\victory.exe'
    $needBuild = $false
    $needTranslate = $false

    if ($currentTag -eq $tag) {
        Set-Progress 'check' 10 "Gia sul tag $tag."
        $buildInfo = Join-Path $root 'build-info.txt'
        $buildCommit = ''
        if (Test-Path -LiteralPath $buildInfo) {
            $line = Get-Content -LiteralPath $buildInfo -ErrorAction SilentlyContinue | Where-Object { $_ -like 'commit=*' } | Select-Object -First 1
            if ($line) { $buildCommit = $line.Substring(7).Trim() }
        }
        if (-not (Test-Path -LiteralPath $exe)) {
            $needBuild = $true
        } elseif ($buildCommit -and $buildCommit -ne $headNow) {
            $needBuild = $true
        } else {
            $newest = Get-ChildItem -LiteralPath (Join-Path $repo 'crates') -Recurse -File -ErrorAction SilentlyContinue |
                Where-Object { ($_.Extension -eq '.rs' -or $_.Extension -eq '.toml') -and ($_.FullName -notmatch '\\target\\') } |
                Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if ($newest -and $newest.LastWriteTime -gt (Get-Item -LiteralPath $exe).LastWriteTime) { $needBuild = $true }
        }
        if ($needBuild) { Set-Progress 'check' 10 'Exe non allineato: ricompilo.' } else { Set-Progress 'check' 10 'Exe gia aggiornato.' }
    } else {
        Set-Progress 'checkout' 12 "Aggiorno a $tag..."
        git -C $repo checkout -B "release-$tag" "$tag" 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Checkout di $tag fallito." }
        $needBuild = $true
        $needTranslate = $true
        if ((Get-Item -LiteralPath $patch).Length -gt 0) {
            Set-Progress 'patch' 14 'Riapplico Save Pipelines & Quit...'
            git -C $repo apply --3way "$patch" 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Set-Progress 'patch' 14 'Patch non applicabile: ripristino...'
                git -C $repo reset --hard | Out-Null
                git -C $repo checkout $branch | Out-Null
                git -C $repo branch -D "release-$tag" 2>$null | Out-Null
                throw "Patch non applicabile a $tag. Ripristinato $branch; patch salvata in $patch."
            }
        }
    }

    if ($needBuild) {
        Set-Progress 'build' 10 'Compilazione (cargo build --release)...'
        $script:buildCount = 0
        & $cargo build --release --manifest-path (Join-Path $repo 'Cargo.toml') 2>&1 | ForEach-Object {
            $line = "$_"
            Write-Host $line
            if ($line -match 'Compiling') {
                $script:buildCount++
                $pct = [Math]::Min(44, 10 + $script:buildCount)
                Set-Progress 'build' $pct ("Compilo: " + $line.Trim())
            }
        }
        if ($LASTEXITCODE -ne 0) { throw 'Build fallita.' }
        $head = "$(git -C $repo rev-parse HEAD)".Trim()
        @("commit=$head", "built=$((Get-Date).ToString('o'))") | Set-Content -LiteralPath (Join-Path $root 'build-info.txt') -Encoding ASCII
        Set-Progress 'build' 45 'Build OK.'
    } else {
        Set-Progress 'build' 45 'Nessuna compilazione necessaria.'
    }

    if ($needTranslate) {
        Set-Progress 'translate' 46 'Traduzione shader...'
        & powershell -NoProfile -ExecutionPolicy Bypass -File $run -Mode translate 2>&1 | ForEach-Object {
            $line = "$_"
            Write-Host $line
            if ($line -match '(\d+) shaders in the cache') {
                $n = [int]$matches[1]
                $pct = [Math]::Min(59, 45 + [int]($n * 14 / 25985))
                Set-Progress 'translate' $pct "Shader $n / 25985"
            }
        }
        Set-Progress 'translate' 60 'Shader pronti.'
    } else {
        Set-Progress 'translate' 60 'Traduzione non necessaria.'
    }

    Set-Progress 'warm' 61 'WarmAll pipeline...'
    & powershell -NoProfile -ExecutionPolicy Bypass -File $run -Mode warm -WarmAll 2>&1 | ForEach-Object {
        $line = "$_"
        Write-Host $line
        if ($line -match '(\d+) of (\d+)') {
            $n = [int]$matches[1]
            $t = [int]$matches[2]
            if ($t -gt 0) {
                $pct = [Math]::Min(95, 60 + [int]($n * 35 / $t))
                Set-Progress 'warm' $pct "Pipeline $n / $t"
            }
        } elseif ($line -match '(\d+) made in') {
            Set-Progress 'warm' 95 ("Pipeline pronte: " + $matches[1])
        }
    }

    Set-Progress 'done' 100 'Aggiornamento e preparazione completati. Puoi avviare il gioco.'
    End-Script
} catch {
    Set-Progress 'error' 0 $_.Exception.Message
    End-Script
    exit 1
}
