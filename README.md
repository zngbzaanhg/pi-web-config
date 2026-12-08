# pi-web 自定义配置仓库

这是我的 pi-web / pi 个性化配置与补丁的备份仓库，用于**换电脑后一键还原**。

> 本仓库必须保持 **Private（私有）**。`config/` 里可能包含模型服务地址与密钥类的配置信息。

## 目录说明

```
config/                  pi agent 的配置（mcp / models / settings），不含会话
patches/static/          改过的前端构建产物（图片 Alt+滚轮缩放等）
patches/api/             改过的服务端路由（MCP 的 UNC 跳过、资源管理器桥接）
bridge/                  资源管理器桥接脚本（服务在 Session 0 无法弹窗，由用户会话代开）
scripts/                 一键修复 BAT + 看护脚本
bin/nssm.exe             注册 Windows 服务用的 nssm
install.ps1              新电脑一键安装脚本
```

## 已包含的自定义

1. **图片查看器**：Alt+滚轮以鼠标为锚点缩放（20%–800%），放大后可按住左键拖动平移，右下角/四角都能拖到；Ctrl+滚轮交还浏览器网页缩放。覆盖右侧文件面板与聊天气泡大图预览两套查看器。
2. **MCP 的 UNC 跳过**：项目在 `\\server\...` 网络共享时，`/api/mcp` 不再卡死（原来会同步遍历远程项目配置，SMB 一慢整站冻结）。
3. **“在资源管理器中打开/显示”**：pi-web 以 Windows 服务运行在 Session 0，`explorer.exe` 弹不出来。改为写请求队列，由用户会话的桥接进程代开。
4. **四套文献 MCP**：arXiv / Semantic Scholar / Crossref / CNKI（uvx 启动，定义见 `config/mcp.json`）。
5. **服务化 + 看护**：NSSM 服务 `PiWeb-Server`（开机自启、无控制台）、`PiWeb-Watchdog` 任务每 2 分钟体检、失败自动重启（有任务在跑时会先等 10 分钟，避免杀任务）。

## 新电脑安装

前置：Windows、Node.js ≥ 22、能访问 npm。

```powershell
# 以管理员身份打开 PowerShell
cd <本仓库目录>
Set-ExecutionPolicy Bypass -Scope Process -Force
.\install.ps1
```

可选参数：

```powershell
.\install.ps1 -PiWebDir "D:\软件\agent\piweb"   # 安装目录（默认自动挑 D: 或 %LOCALAPPDATA%）
.\install.ps1 -SkipConfig                        # 只装服务与补丁，不覆盖配置
.\install.ps1 -SkipModels                        # 不写入 models.json（别人的内网模型服务地址不通用时用）
```

脚本会：

1. 检查 Node 版本（需要 22+）；
2. `npm install @agegr/pi-web@0.20.0`（**版本被锁死**，补丁是按 0.20.0 的构建产物做的）；
3. 覆盖打补丁的三个文件（原文件先备份为 `*.before-install`）；
4. 把 `config/` 复制到 `%SystemRoot%\System32\config\systemprofile\.pi\agent`（先备份同名文件），并自动把 `mcp.json` 里的 `uvx` 路径改成当前机器的实际路径；
5. 注册 `PiWeb-Server` 服务、`PiWeb-Watchdog` 计划任务、资源管理器桥接的开机自启；
6. 启动服务并等 `http://127.0.0.1:30141/` 返回 200。

## 给别人用（分享）

这个仓库默认是 **Private**，别人直接打开链接会 404。两种分享方式：

**方式一：加协作者（推荐，仓库保持不公开）**

仓库 → Settings → Collaborators → Add people，填对方的 GitHub 用户名。
对方用自己的账号 clone（需要在他自己的 GitHub 账号里加一把 SSH key）：

```powershell
git clone git@github.com:zngbzaanhg/pi-web-config.git
```

**方式二：转为 Public（任何人有链接就能 clone）**

Settings → General → 最下方 Danger Zone → Change repository visibility → Make public。
转公开前建议先删掉 `config/models.json`（含内网地址 `192.168.1.13`）与 `config/settings.json` 里的个人偏好，只留模板。

**对方机器需要自己准备的东西**

- Node.js 22+
- `uvx`（四个文献 MCP 的前提）：`python -m pip install uv`，装完重跑 `install.ps1` 让它改路径
- 模型服务：`models.json` 里指向 `192.168.1.13` 的内网 Ollama 别人用不了，用 `-SkipModels` 跳过，然后在他自己的 pi-web 设置页里配模型

## 重要警告

- **升级 pi-web 会冲掉补丁**。`npm install/update` 之后，`patches/` 里的文件需要重新覆盖一次（重跑 `install.ps1` 即可）。
- 仓库**不包含**：`sessions/`（历史对话，体积大且含隐私）、`auth.json`（登录令牌）、`npm/` 缓存。
- 历史对话请在旧机器上单独备份 `%SystemRoot%\System32\config\systemprofile\.pi\agent\sessions\`，需要时整目录拷回。

## 变更记录

- 2026-12-03：建立仓库；收录图片缩放（Alt+滚轮、锚点缩放、拖动平移）、MCP UNC 补丁、资源管理器桥接、四套文献 MCP 配置、服务与看护脚本。
