# PiWeb watchdog: two failed checks, one repair, then up to 3 minutes of recovery checks.
$url = "http://127.0.0.1:30141/"
$dir = Join-Path $PSScriptRoot "logs"
$log = Join-Path $dir "watchdog.log"
$state = Join-Path $dir "watchdog-fail.txt"
$restartState = Join-Path $dir "watchdog-restart-at.txt"

if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

function Write-Log([string]$msg) {
    "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $msg" | Out-File -FilePath $log -Append -Encoding utf8
}

function Test-PiWeb([int]$timeoutSec = 20) {
    try {
        $resp = Invoke-WebRequest $url -UseBasicParsing -TimeoutSec $timeoutSec
        return ($resp.StatusCode -eq 200)
    } catch {
        return $false
    }
}

if (Test-PiWeb) {
    Remove-Item $state -Force -ErrorAction SilentlyContinue
    exit 0
}

$failCount = 0
if (Test-Path $state) {
    $raw = Get-Content $state -Raw -ErrorAction SilentlyContinue
    if ($raw -match '^\s*\d+\s*$') { $failCount = [int]$raw.Trim() }
}
$failCount++
Set-Content -Path $state -Value $failCount
Write-Log "health check FAILED (consecutive #$failCount), port 30141 not responding"

if ($failCount -lt 2) { exit 0 }

# Never kill a run in progress: the agent lives inside the web process.
function Test-AgentRunning {
    try {
        $resp = Invoke-WebRequest "http://127.0.0.1:30141/api/agent/running" -UseBasicParsing -TimeoutSec 8
        $data = $resp.Content | ConvertFrom-Json
        return (@($data.runningSessionIds).Count -gt 0)
    } catch {
        return $false
    }
}

$deferState = Join-Path $dir "watchdog-defer-since.txt"
if (Test-AgentRunning) {
    $deferredSince = $null
    if (Test-Path $deferState) {
        $rawDefer = Get-Content $deferState -Raw -ErrorAction SilentlyContinue
        [DateTime]::TryParse($rawDefer, [ref]$deferredSince) | Out-Null
    }
    if (-not $deferredSince) { $deferredSince = Get-Date }
    Set-Content -Path $deferState -Value $deferredSince.ToString("o")
    if (((Get-Date) - $deferredSince).TotalMinutes -lt 10) {
        Write-Log "restart deferred: an agent run is active (#$failCount)"
        exit 0
    }
    Write-Log "run still active after 10 minutes of failure; restarting anyway"
} else {
    Remove-Item $deferState -Force -ErrorAction SilentlyContinue
}

$now = Get-Date
if (Test-Path $restartState) {
    $rawRestart = Get-Content $restartState -Raw -ErrorAction SilentlyContinue
    $lastRestart = [DateTime]::MinValue
    if ([DateTime]::TryParse($rawRestart, [ref]$lastRestart)) {
        if (($now - $lastRestart).TotalMinutes -lt 10) {
            Write-Log "restart skipped: 10-minute cooldown is active"
            exit 0
        }
    }
}

Set-Content -Path $restartState -Value $now.ToString("o")
try {
    Write-Log "repair started"
    Stop-Service "PiWeb-Server" -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 4
    Get-CimInstance Win32_Process | Where-Object {
        $_.Name -eq 'node.exe' -and $_.CommandLine -and
        ($_.CommandLine.Contains('@agegr\pi-web') -or $_.CommandLine.Contains('next start -p 30141'))
    } | ForEach-Object {
        Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
    }
    $portFree = $false
    for ($i = 0; $i -lt 12; $i++) {
        $listener = netstat -ano | Select-String ':30141\s+.*LISTENING'
        if (-not $listener) {
            $portFree = $true
            break
        }
        Start-Sleep -Seconds 5
    }
    if (-not $portFree) {
        Write-Log "repair aborted: port 30141 is still occupied by an old process"
        exit 1
    }
    Start-Service "PiWeb-Server"
    Write-Log "PiWeb-Server started; waiting for recovery"

    $recovered = $false
    for ($i = 0; $i -lt 12; $i++) {
        Start-Sleep -Seconds 10
        if (Test-PiWeb 15) {
            $recovered = $true
            break
        }
    }

    if ($recovered) {
        Write-Log "recovered after repair"
        Remove-Item $state -Force -ErrorAction SilentlyContinue
        exit 0
    }

    Write-Log "still unresponsive after 3-minute recovery window"
    exit 1
} catch {
    Write-Log ("repair failed: " + $_.Exception.Message)
    exit 1
}
