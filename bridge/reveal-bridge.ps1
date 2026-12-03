# PiWeb 资源管理器桥接：pi-web 以 Windows 服务（Session 0）运行时无法弹出资源管理器，
# 该脚本在用户桌面会话中轮询请求队列，代为打开资源管理器。
$queue = "C:\ProgramData\pi-web-reveal"
$log = Join-Path $queue "bridge.log"

if (-not (Test-Path $queue)) { New-Item -ItemType Directory -Path $queue -Force | Out-Null }

function Write-Log([string]$msg) {
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $msg"
    Add-Content -LiteralPath $log -Value $line -Encoding utf8
    try {
        $content = Get-Content -LiteralPath $log -ErrorAction SilentlyContinue
        if ($content.Count -gt 400) { $content | Select-Object -Last 200 | Set-Content -LiteralPath $log -Encoding utf8 }
    } catch { }
}

Write-Log "bridge started (session $([System.Diagnostics.Process]::GetCurrentProcess().SessionId))"

while ($true) {
    try {
        $items = Get-ChildItem -LiteralPath $queue -Filter *.json -ErrorAction SilentlyContinue
        foreach ($item in $items) {
            $payload = $null
            try { $payload = Get-Content -LiteralPath $item.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
            if ($payload -and $payload.path) {
                try {
                    if ($payload.isFile) {
                        Start-Process -FilePath "explorer.exe" -ArgumentList "/select,`"$($payload.path)`""
                    } else {
                        Start-Process -FilePath "explorer.exe" -ArgumentList "`"$($payload.path)`""
                    }
                    Write-Log "opened explorer: $($payload.path) (file=$($payload.isFile))"
                } catch {
                    Write-Log "failed to open $($payload.path): $($_.Exception.Message)"
                }
            }
            Remove-Item -LiteralPath $item.FullName -Force -ErrorAction SilentlyContinue
        }
    } catch {
        Write-Log "loop error: $($_.Exception.Message)"
    }
    Start-Sleep -Milliseconds 400
}
