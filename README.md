# Workstation Bootstrap

新机器可以只装基础环境，也可以选择个人入口，一次装完基础和个人软件。以目标用户身份执行。中断后重新运行原命令即可。

## macOS / Linux

Mac 可以直接用系统自带的 Terminal。默认 zsh 可运行下面的 Bash 命令，无需提前安装 Git、Homebrew、Oh My Zsh 或完整 Xcode。使用普通账户启动，按 Homebrew 提示确认并输入管理员密码，避免给整个脚本加 `sudo`。

**双击启动**。下载仓库并解压，打开 `setup-new-mac.command`，选择环境检查、清单预览、基础安装或完整安装。单独复制这个入口时会联网下载 `main` 分支的安装程序。若 U 盘未保留执行权限，可在终端输入 `/bin/bash` 和一个空格，拖入文件后按回车。

**先检查新 Mac**。在解压后的仓库目录执行以下命令。`--plan` 只显示清单。`--doctor` 检查系统、开发工具、命令路径、Shell 配置语法、权限、磁盘空间和三个下载站点，不安装软件、不写配置。尚未安装的组件会标为待准备。网络检查失败时诊断返回非零，安装时仍会尝试实际下载。

```bash
/bin/bash install.sh --doctor
/bin/bash install.sh --personal --plan
```

首次安装 Homebrew 时，官方安装程序会处理 Apple 命令行工具。已有 Homebrew 或官方安装后工具仍未就绪时，脚本会请求系统安装。若有弹窗请点击“安装”，脚本每 5 秒检查一次，最多等待 30 分钟。等待期间无需按回车，超时或中断后可重新运行。

安装日志保存在 `~/Library/Logs/workstation-bootstrap/`，按次记录安装步骤、输出和失败状态。分享日志前请检查其中的本机路径和第三方安装器输出。Homebrew、开发工具、Git 或 mise 失败时会停止。可选软件失败时会继续尝试其余项目，最后列出失败项并返回非零状态。安装后打开新终端窗口使环境变量生效。

仅安装基础环境：

```bash
curl -fsSL https://raw.githubusercontent.com/ZephyrCICD/workstation-bootstrap/main/install.sh -o workstation.sh && bash workstation.sh
```

安装基础环境和个人软件：

```bash
curl -fsSL https://raw.githubusercontent.com/ZephyrCICD/workstation-bootstrap/main/personal.sh -o workstation-personal.sh && bash workstation-personal.sh
```

新机默认用 `$HOME/sdk` 作为 mise 数据目录。基础、个人和仅 SDK 三种安装方式都支持 `--sdk-root`，例如 `bash workstation.sh --sdk-root "$HOME/Developer/SDKs"`。以后省略参数会复用已保存的选择。用 `mise where maven@3.6.3` 可以查看具体版本的安装路径。

macOS 使用默认 zsh 时，从 Dock 启动的 IDEA 会读取登录 shell 环境。脚本在 JetBrains 读取环境时将所选目录的 mise shims 放在 PATH 首位，并提供 JDK 17 的 `JAVA_HOME` 和 Maven 3.6.3 的 `MAVEN_HOME`。安装后完全退出并重新启动 IDEA，让 Agent 在项目目录运行 `java -version` 和 `mvn -v` 核对实际版本。IDEA 自己的 Maven 构建可在 Maven home path 选择 `MAVEN_HOME`，Project SDK 可按项目选 8、17 或 25。独立运行或重设环境的插件需要在其自身配置中指定工具路径。

## Windows PowerShell

```powershell
# 基础环境用 install.ps1；基础加个人软件改为 personal.ps1
$entry = 'install.ps1'
$file = Join-Path $env:TEMP "workstation-$entry"
Invoke-WebRequest -UseBasicParsing "https://raw.githubusercontent.com/ZephyrCICD/workstation-bootstrap/main/$entry" -OutFile $file -ErrorAction Stop
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $file
```

WSL 默认使用 **WSL 2 + Ubuntu-24.04**。Windows 入口把开发工具装在 Windows 用户环境中。如果也需要在 Ubuntu 内使用独立的 Linux 开发环境，完成发行版首次初始化后，在 Ubuntu 终端执行上面的 Linux 安装命令。两个 Windows 入口均接受发行版名和 WSL 版本。可先用 `wsl --list --online` 查询可用名字，例如：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $file -WslDistro Ubuntu-22.04 -WslVersion 2
```

脚本设置新发行版默认 WSL 版本，检查目标发行版是否已注册。已安装但版本不同的目标会执行转换。首次启用系统功能可能要求管理员授权和重启，重启后用相同参数重跑。用 `wsl -l -v` 核对，首次运行 `wsl -d Ubuntu-24.04`（或指定的名称）完成用户初始化。

WSL 2 模式会在选定发行版内安装 Docker Engine 和 Compose v2，默认 Ubuntu 24.04 使用发行版的 APT 包。Docker 随该发行版的 systemd 启动。脚本会把默认 Linux 用户加入 `docker` 组，该组在发行版内拥有相当于 root 的权限。如果首次启动时还没创建 Linux 用户，完成用户设置后再运行一次脚本。WSL 1 和仅 SDK 模式会跳过 Docker。

重新打开 PowerShell，可以直接运行 `docker version`、`docker compose version`，也可以在含 Compose 文件的项目目录运行 `docker compose up -d`。Windows 入口会调用所选 WSL 发行版的 Docker CLI，与 Ubuntu 共用镜像、容器和卷。显式指定挂载源等绝对路径时用 WSL 写法，如 `/mnt/d/projects`。已有系统级 Docker CLI 优先时，脚本会提示 WSL 入口的完整路径。

Windows 新机默认使用 `%USERPROFILE%\sdk`，已有的用户级 `MISE_DATA_DIR` 会继续生效。两个入口均可指定目录，例如在下载脚本后运行：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $file -AppRoot 'D:\App' -SdkRoot 'D:\SDK'
```

`-SdkRoot` 设置当前用户的 mise 数据目录（含各版本 SDK 和 shims），新开的终端和 IDE 会继承。已有 mise 工具保存在原目录，换目录后按需重新安装。`-AppRoot` 为 WinGet 安装器请求独立子目录，magpie 和新装的 WSL 发行版也使用该目录。已有应用和发行版保留原位置。安装器对目录参数的支持各异，Microsoft Store、系统组件和独立 Codex 安装器使用各自的默认位置，临时缓存也可能使用系统盘。重跑请沿用相同参数。脚本将 mise shims 放在用户 PATH 首位，并按 PEP 514 在当前用户注册表登记 Python 的真实解释器路径，供支持此机制的 IDE 发现。如果系统 PATH 中的 WindowsApps 抢先匹配，按脚本提示在「应用执行别名」里关闭 App Installer 的 Python 别名。重新打开终端或 IDE 后，可用 `python -c "import sys; print(sys.executable)"` 验证实际解释器。

## 安装范围

| 平台 | 基础环境 | 个人入口额外安装 |
| --- | --- | --- |
| 共用 | Git、GitHub CLI（`gh`）、mise、JDK 8 / 17 / 25（默认 17）、Maven 3.6.3、Node 24、Python 3.14、Go、Codex CLI、Claude Code、Antigravity CLI、Starship | Another Redis Desktop Manager、DBX、VS Code、JetBrains Toolbox、Claude Desktop、Obsidian、T3 Code、Zulip、Bruno、Zed、Tailscale、Antigravity Desktop（按平台可用性安装） |
| macOS | PlistEdit Pro、Homebrew、Oh My Zsh、Mole.app、magpie、Sublime Text、Chrome、Ghostty、OrbStack、Apple Command Line Tools（含 Clang 和 macOS SDK） | 微信输入法、Mos、ClashMac、AlDente、HapiGo、Outlook、ChatGPT、Apple Silicon 版 n2n；Hillstone Secure Connect 按网关要求手动选择 |
| Linux | 发行版基础包（APT 系统先运行 `apt-get update`，再补装 `openssh-server` 等缺失包）、Bash、Sublime Text、magpie（x64/ARM64）、Chrome（x64）、Ghostty（有对应系统包时安装，否则提示） | Claude Desktop 支持 Ubuntu 22.04+ / Debian 12+ 的 amd64 或 arm64。T3 Code 使用 AppImage，Hillstone 按网关选择客户端 |
| Windows | 7-Zip、WSL 2 内的 Docker Engine 和 Compose、magpie（x64/ARM64）、Chrome、Sublime Text、PowerShell 主题 | Clash Verge Rev、Outlook、ChatGPT；Hillstone 使用组织提供的客户端 |

Apple Silicon 的 n2n 使用 fork 已发布的安装器，安装 edge、supernode 以及需要的 TAP/TUN 驱动。若 macOS 提示审批系统扩展，请完成系统设置中的授权并按提示重启。个人网络参数与 SSH 身份通过自己的私有介质恢复。[n2n 发布包](https://github.com/ZephyrCICD/n2n/releases/tag/v3.0.0-m1.5)

Mac 个人入口安装微信输入法后，会在当前登录用户下启用微信拼音。若 ABC 已启用，脚本确认微信拼音切换成功后再尝试从输入源列表移除 ABC。若系统限制移除最后一个键盘布局，或需要手动批准输入法，末尾会显示操作路径。整个过程可保持 SIP 开启。

## 续装与验证

重新执行同一入口即可续装。macOS 查询应用包及其可执行文件、Homebrew 安装记录；Windows 查询 WinGet、WSL 注册信息和独立程序；Linux 查询系统包、Flatpak 或独立程序。mise 复用已安装的相应版本。手动安装或登录、驱动授权等事项见运行输出。下载被打断的包可能需要重新下载。

使用 `--plan` / `-Plan` 预览。原有的 `--desktop` / `-Desktop` 兼容入口仍包含基础和个人软件。已有 mise 时可通过基础入口指定 `--sdk-only` / `-SdkOnly`，只安装和验证 SDK。macOS/Linux 需要 Bash 和 curl；Windows 通过微软的命令行包管理工具 WinGet 检查和安装应用（例如 Git 和 Chrome）。在项目目录用 mise 配置覆盖全局版本。可执行 `mise exec -- mvn -v`、`mise exec -- go version` 检查。GUI 插件可使用 `mise which node` 和 `mise where java@temurin-17` 给出的实际路径。

维护者可在 macOS 上运行 `/bin/bash test-mac.sh`。测试使用临时用户目录和模拟安装器，覆盖首次安装、断网、超时、关键依赖失败、单个软件失败和重复运行。

代码采用 MIT 许可。
