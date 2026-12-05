# Workstation Bootstrap

用 mise 准备 macOS、Linux 和 Windows 开发环境，并设置 Starship 终端提示符。以目标用户身份打开终端运行。Windows 需要 App Installer 提供的 WinGet，Unix 需要 Bash 和 curl。Linux 支持 apt、dnf 和 pacman，可在其他发行版预装所需基础工具后运行。

## macOS 或 Linux

```bash
curl -fsSL https://raw.githubusercontent.com/ZephyrCICD/workstation-bootstrap/main/install.sh -o workstation-install.sh && bash workstation-install.sh --desktop
```

## Windows PowerShell

```powershell
$script = Join-Path $env:TEMP 'workstation-install.ps1'
Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/ZephyrCICD/workstation-bootstrap/main/install.ps1' -OutFile $script -ErrorAction Stop
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -Desktop
```

去掉 `--desktop` 或 `-Desktop` 可只装开发环境。用 `--plan` 或 `-Plan` 查看计划。已有 mise 时，`--sdk-only` 或 `-SdkOnly` 只安装并验证 SDK。Unix 软件包管理器可能会提示输入管理员密码，Windows 商店软件可能要求登录。

Windows 默认安装 WSL。首次启用系统组件时，请接受 Windows 的管理员授权提示。如果提示需要重启，请重启后重新执行脚本。当前用户已有 Linux 发行版时会沿用它，新设备默认安装 Ubuntu。运行 `wsl -l -v` 查看状态，首次运行 `wsl -d Ubuntu` 时完成 Linux 用户初始化。[Microsoft WSL 安装说明](https://learn.microsoft.com/windows/wsl/install)

## SDK 与主题

| 工具 | 默认配置 |
| --- | --- |
| JDK | Zulu 8、Temurin 17、Temurin 25，全局使用 17 |
| Maven | 3.6.3 |
| Node | 24 系列 |
| Python | 3.14 系列 |
| Shell | macOS 和 Linux 配置 Oh My Zsh、Git 插件、自动建议、语法高亮、zoxide 和 Starship。Linux 同时配置 Bash。Windows 配置执行脚本所用 PowerShell 的用户配置文件。 |

mise 在用户全局配置里更新上述默认版本。项目可以用自己的 mise.toml 覆盖。JDK、Node 和 Python 的系列选择会解析适合系统的补丁版本。打开新终端后可执行以下命令检查，或在项目目录中验证覆盖后的版本。

```sh
mise exec -- java -version
mise exec java@temurin-25 -- javac -version
mise exec -- mvn -v
mise exec -- node -v
mise exec -- python --version
```

GUI 插件可在项目目录运行 `mise which node` 来获取可填写的完整路径；需要 JDK 目录的 IDE 使用 `mise where java@temurin-17`。macOS/Linux 的 shims 默认位于 ~/.local/share/mise/shims，Windows 默认位于 %LOCALAPPDATA%\mise\shims。在插件自己的命令执行环境中核对 Maven 和 Java 版本。

## 软件范围

基础安装包括 Git、mise、Codex CLI、Claude Code 和 Antigravity CLI（命令为 `agy`）。Codex 使用 OpenAI 的独立安装器。桌面选项也包含专有软件，许可、登录和首次系统授权由对应应用处理。

| 平台 | 桌面选项 |
| --- | --- |
| macOS | Homebrew 安装 Mole.app、 Antigravity Desktop、Claude Desktop、Ghostty、Obsidian、T3 Code、Zed、magpie、AlDente、Bruno、Zulip、Outlook、ChatGPT、OrbStack、VS Code 和 JetBrains Toolbox。 |
| Linux | Antigravity Desktop 使用 Google 的 x64/ARM64 压缩包安装到用户目录，并添加应用菜单入口。Claude Desktop 使用 Anthropic 的 APT 源，支持 Ubuntu 22.04+、Debian 12+ 的 amd64/arm64。Flatpak 安装 Obsidian、Zed、Bruno、Zulip、VS Code、JetBrains Toolbox。在 x86_64 和 arm64 上通过上游 release 安装 T3 Code AppImage 和 magpie，到 ~/.local/bin。Ghostty 按发行版安装。 |
| Windows | WinGet 安装 Antigravity Desktop、Claude Desktop、Obsidian、T3 Code、Zed、Bruno、Zulip、VS Code 和 JetBrains Toolbox。通过 Microsoft Store 安装 ChatGPT 和 Outlook。脚本末尾提供 magpie 下载入口。 |

运行后按终端输出重试失败项目。在 Toolbox 中选择 IDE。个人 SSH 身份、Git 用户信息、公司仓库、VPN、应用授权和工作目录通过自己的私有介质另行迁移。本仓库采用 MIT 许可。
