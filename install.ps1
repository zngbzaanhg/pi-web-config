# pi-web 自定义配置一键安装（新电脑）
# 用法（管理员 PowerShell）： .\install.ps1
param(
    [string]$PiWebDir = "",
    [switch]$SkipConfig,
    [switch]$SkipModels,
    [string]$PiWebVersion = "0.20.0"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$port = 30141

# 没指定安装目录时自动挑一个存在的盘，避免别人机器没有 D: 盘
if ([string]::IsNullOrWhiteSpace($PiWebDir)) {
    if (Test-Path "D:\") { $PiWebDir = "D:\软件\agent\piweb" }
    else { $PiWebDir = Join-Path $env:LOCALAPPDATA "piweb" }
}

function Step([string]$msg) { Write-Host "`n=== $msg ===" -ForegroundColor Cyan }
function Warn([string]$msg) { Write-Host "!! $msg" -ForegroundColor Yellow }
function Fail([string]$msg) { Write-Host "XX $msg" -ForegroundColor Red; exit 1 }

$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Fail "请用管理员身份运行 PowerShell 后重新执行本脚本。" }

Step "1/8 检查 Node.js"
$node = (Get-Command node -ErrorAction SilentlyContinue)
if (-not $node) { Fail "未找到 node。请先安装 Node.js 22 或更新版本（https://nodejs.org）。" }
$ver = (& node -v).TrimStart('v')
$major = [int]($ver.Split('.')[0])
if ($major -lt 22) { Fail "Node 版本 $ver 过低，至少需要 22。" }
Write-Host "Node $ver 可用。"

Step "2/8 准备安装目录 $PiWebDir"
if (-not (Test-Path $PiWebDir)) { New-Item -ItemType Directory -Path $PiWebDir -Force | Out-Null }
Push-Location $PiWebDir
try {
    if (-not (Test-Path "$PiWebDir\package.json")) {
        '{
  "dependencies": {
    "@agegr/pi-web": "^0.20.0"
  }
}' | Set-Content -LiteralPath "$PiWebDir\package.json" -Encoding UTF8
    }
    $installedPkg = Join-Path $PiWebDir "node_modules\@agegr\pi-web\package.json"
    $needInstall = $true
    if (Test-Path $installedPkg) {
        $iv = (Get-Content -LiteralPath $installedPkg -Raw | ConvertFrom-Json).version
        if ($iv -eq $PiWebVersion) { $needInstall = $false; Write-Host "已安装 pi-web $iv，跳过下载。" }
        else { Warn "已存在 pi-web $iv（不是补丁对应的 $PiWebVersion），将重新安装。" }
    }
    if ($needInstall) {
        Write-Host "npm install @agegr/pi-web@$PiWebVersion ..."
        & npm install --prefix $PiWebDir "@agegr/pi-web@$PiWebVersion" 2>&1 | Select-Object -Last 6
        if ($LASTEXITCODE -ne 0) { Fail "npm install 失败，请检查网络或 npm 配置。" }
    }
} finally { Pop-Location }

$pkgRoot = Join-Path $PiWebDir "node_modules\@agegr\pi-web"
$iv = (Get-Content -LiteralPath (Join-Path $pkgRoot "package.json") -Raw | ConvertFrom-Json).version
if ($iv -ne $PiWebVersion) { Fail "当前版本 $iv 与补丁目标 $PiWebVersion 不一致。补丁按版本制作，强行覆盖会白屏。请告知维护者按新版本重建补丁。" }

Step "3/8 覆盖补丁文件"
$map = @(
    @{ src = "patches\static\page-bfa67f7416f10241.js"; dst = "$pkgRoot\.next\static\chunks\app\page-bfa67f7416f10241.js" },
    @{ src = "patches\api\mcp-route.js";                 dst = "$pkgRoot\.next\server\app\api\mcp\route.js" },
    @{ src = "patches\api\open-in-explorer-route.js";    dst = "$pkgRoot\.next\server\app\api\open-in-explorer\route.js" }
)
foreach ($m in $map) {
    $s = Join-Path $root $m.src
    if (-not (Test-Path $s)) { Fail "缺少补丁文件 $($m.src)" }
    if (Test-Path $m.dst) { Copy-Item -LiteralPath $m.dst -Destination "$($m.dst).before-install" -Force }
    Copy-Item -LiteralPath $s -Destination $m.dst -Force
    Write-Host "已覆盖 $($m.dst.Replace($pkgRoot,'...'))"
}

Step "4/8 还原 pi 配置"
$agentDir = "$env:SystemRoot\System32\config\systemprofile\.pi\agent"
if ($SkipConfig) {
    Write-Host "已指定 -SkipConfig，跳过配置还原。"
} else {
    New-Item -ItemType Directory -Path $agentDir -Force | Out-Null
    $stamp = Get-Date -Format "yyyyMMddHHmmss"
    $filesToRestore = @("mcp.json", "settings.json")
    if (-not $SkipModels) { $filesToRestore += "models.json" }
    foreach ($f in $filesToRestore) {
        $src = Join-Path $root "config\$f"
        if (Test-Path $src) {
            $dst = Join-Path $agentDir $f
            if (Test-Path $dst) { Copy-Item -LiteralPath $dst -Destination "$dst.bak_$stamp" -Force }
            Copy-Item -LiteralPath $src -Destination $dst -Force
            Write-Host "已还原 $f"
        }
    }

    # mcp.json 里写死的是原机器的 uvx 路径，这里改成当前机器实际路径，否则 MCP 全部起不来
    $mcpDst = Join-Path $agentDir "mcp.json"
    if (Test-Path $mcpDst) {
        $uvx = (Get-Command uvx -ErrorAction SilentlyContinue)
        $uvxPath = if ($uvx) { $uvx.Source } else {
            $guess = Join-Path $env:USERPROFILE ".local\bin\uvx.exe"
            if (Test-Path $guess) { $guess } else { $null }
        }
        if ($uvxPath) {
            $json = Get-Content -LiteralPath $mcpDst -Raw | ConvertFrom-Json
            foreach ($name in $json.mcpServers.PSObject.Properties.Name) {
                $json.mcpServers.$name.command = $uvxPath
            }
            $json | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $mcpDst -Encoding UTF8
            Write-Host "mcp.json 的 uvx 路径已改为：$uvxPath"
        } else {
            Warn "未找到 uvx，四个文献 MCP 会启动失败。请先执行 `python -m pip install uv`（或 pipx install uv），再重跑本脚本。"
        }
    }
    if ($SkipModels) { Write-Host "已指定 -SkipModels，未写入 models.json（模型服务需自己配）。" }
    Write-Host "提示：sessions（历史对话）不在本仓库，需要时单独拷贝 sessions 目录。"
}

Step "5/8 注册 Windows 服务 PiWeb-Server"
$nssm = Join-Path $root "bin\nssm.exe"
if (-not (Test-Path $nssm)) { Fail "缺少 bin\nssm.exe" }
$svc = Get-Service -Name "PiWeb-Server" -ErrorAction SilentlyContinue
if ($svc) {
    Write-Host "服务已存在，重设启动命令。"
    & $nssm stop PiWeb-Server | Out-Null
    Start-Sleep -Seconds 3
} else {
    & $nssm install PiWeb-Server | Out-Null
}
$nodeExe = (Get-Command node).Source
$app = Join-Path $PiWebDir "node_modules\@agegr\pi-web\bin\pi-web.js"
& $nssm set PiWeb-Server Application $nodeExe | Out-Null
& $nssm set PiWeb-Server AppParameters "`"$app`" --no-open" | Out-Null
& $nssm set PiWeb-Server AppDirectory $PiWebDir | Out-Null
& $nssm set PiWeb-Server AppNoConsole 1 | Out-Null
& $nssm set PiWeb-Server Start SERVICE_AUTO_START | Out-Null
& $nssm set PiWeb-Server AppEnvironmentExtra "PI_WEB_IDLE_TIMEOUT_MS=0" | Out-Null
& $nssm set PiWeb-Server AppStdout (Join-Path $PiWebDir "logs\out.log") | Out-Null
& $nssm set PiWeb-Server AppStderr (Join-Path $PiWebDir "logs\err.log") | Out-Null
if (-not (Test-Path "$PiWebDir\logs")) { New-Item -ItemType Directory -Path "$PiWebDir\logs" -Force | Out-Null }
Write-Host "服务命令已设置。"

Step "6/8 安装看护脚本与一键修复"
Copy-Item -LiteralPath (Join-Path $root "scripts\watchdog.ps1") -Destination "$PiWebDir\watchdog.ps1" -Force
Copy-Item -LiteralPath (Join-Path $root "scripts\一键修复Pi网页版.bat") -Destination "$PiWebDir\一键修复Pi网页版.bat" -Force
& schtasks /create /tn "PiWeb-Watchdog" /tr "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$PiWebDir\watchdog.ps1`"" /sc minute /mo 2 /ru SYSTEM /rl HIGHEST /f | Out-Null
Write-Host "计划任务 PiWeb-Watchdog 已创建（每 2 分钟体检）。"
$desktop = [Environment]::GetFolderPath("Desktop")
$ws = New-Object -ComObject WScript.Shell
$lnk = $ws.CreateShortcut((Join-Path $desktop "一键修复Pi网页版.lnk"))
$lnk.TargetPath = Join-Path $PiWebDir "一键修复Pi网页版.bat"
$lnk.WorkingDirectory = $PiWebDir
$lnk.Save()
Write-Host "桌面快捷方式已创建。"

Step "7/8 安装资源管理器桥接（开机自启）"
Copy-Item -LiteralPath (Join-Path $root "bridge\reveal-bridge.ps1") -Destination "$PiWebDir\reveal-bridge.ps1" -Force
Copy-Item -LiteralPath (Join-Path $root "bridge\reveal-bridge.vbs") -Destination "$PiWebDir\reveal-bridge.vbs" -Force
# 脚本必须是 UTF-8 BOM，否则 Windows PowerShell 5.1 会按 ANSI 解析导致中文注释乱码
$bridgePath = "$PiWebDir\reveal-bridge.ps1"
$txt = [IO.File]::ReadAllText($bridgePath)
[IO.File]::WriteAllText($bridgePath, $txt, (New-Object System.Text.UTF8Encoding($true)))
$startup = [Environment]::GetFolderPath("Startup")
$lnk2 = $ws.CreateShortcut((Join-Path $startup "PiWeb资源管理器桥接.lnk"))
$lnk2.TargetPath = "wscript.exe"
$lnk2.Arguments = "`"$PiWebDir\reveal-bridge.vbs`""
$lnk2.WindowStyle = 7
$lnk2.Save()
Start-Process -FilePath "wscript.exe" -ArgumentList "`"$PiWebDir\reveal-bridge.vbs`""
Write-Host "桥接已启动并加入启动项。"

Step "8/8 启动服务并等待就绪"
& $nssm start PiWeb-Server | Out-Null
$ok = $false
for ($i = 0; $i -lt 18; $i++) {
    Start-Sleep -Seconds 5
    try {
        $r = Invoke-WebRequest "http://127.0.0.1:$port/" -UseBasicParsing -TimeoutSec 10
        if ($r.StatusCode -eq 200) { $ok = $true; break }
    } catch { }
}
if ($ok) {
    Write-Host "`n完成：http://127.0.0.1:$port/ 正常。" -ForegroundColor Green
    Start-Process "http://127.0.0.1:$port/"
} else {
    Warn "服务已启动但网页未响应，请双击桌面上的「一键修复Pi网页版」或查看 $PiWebDir\logs\err.log"
}
