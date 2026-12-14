#!/usr/bin/env bash
# Portable bootstrap for macOS and Linux. Compatible with Bash 3.2.
# Terminal normally starts zsh. Accept an explicit `zsh install.sh` too.
if [ -z "${BASH_VERSION:-}" ] || [ -n "${ZSH_VERSION:-}" ]; then
  exec /bin/bash "$0" "$@"
fi
set -eu -o pipefail

install_sdks() (
  # Resolve the global selection outside any checkout with a project override.
  cd "$HOME" || return 1
  local spec resolved selected=()
  for spec in java@zulu-8 java@temurin-25; do
    mise where "$spec" >/dev/null 2>&1 || mise install "$spec" || return 1
  done
  for spec in java@temurin-17 maven@3.6.3 node@24 python@3.14 go@latest; do
    if resolved=$(mise where "$spec" 2>/dev/null); then
      # Use the installed concrete version, even when the registry has a newer patch.
      resolved=$(cd "$resolved" && pwd -P) || return 1
      selected+=("${spec%@*}@${resolved##*/}")
    else
      selected+=("$spec")
    fi
  done
  mise use --global "${selected[@]}" || return 1
  mise reshim || return 1
  local version
  for version in zulu-8 temurin-17 temurin-25; do
    mise exec "java@$version" -- javac -version || return 1
  done
  local current
  current=$(mise exec -- javac -version 2>&1) || return 1
  case "$current" in *"javac 17."*) ;; *) echo "Expected JDK 17, got $current" >&2; return 1 ;; esac
  current=$(mise exec -- mvn -v) || return 1
  printf '%s\n' "$current"
  case "$current" in *'Apache Maven 3.6.3 '*) ;; *) echo 'Expected Maven 3.6.3.' >&2; return 1 ;; esac
  mise exec -- node --version && mise exec -- python --version && mise exec -- go version
)

plan=no
doctor=no
desktop=no
sdk_only=no
sdk_file="$HOME/.config/workstation-bootstrap/sdk-root"
sdk_root=${MISE_DATA_DIR:-$HOME/sdk}
if [[ -f $sdk_file ]]; then IFS= read -r sdk_root < "$sdk_file"; fi
while (( $# )); do
  case "$1" in
    --doctor) doctor=yes ;;
    --plan) plan=yes ;;
    --personal|--desktop) desktop=yes ;;
    --sdk-only) sdk_only=yes ;;
    --sdk-root) [[ $# -ge 2 ]] || { echo 'Missing --sdk-root directory.' >&2; exit 2; }
      sdk_root=$2
      shift ;;
    *) echo "Usage: bash install.sh [--plan | --doctor] [--personal | --sdk-only] [--sdk-root DIR]" >&2; exit 2 ;;
  esac
  shift
done
case "$sdk_root" in
  '~/'*) sdk_root="$HOME/${sdk_root#??}" ;;
esac
if [[ $sdk_root != /* || $sdk_root == *$'\n'* ]]; then echo 'Use an absolute SDK directory.' >&2; exit 2; fi
export MISE_DATA_DIR="$sdk_root"
echo "mise SDK directory: $MISE_DATA_DIR"
platform=$(uname -s)
case "$platform" in Darwin|Linux) ;; *) echo "Use install.ps1 on Windows."; exit 2 ;; esac
if [[ $sdk_only == yes && $desktop == yes ]]; then echo 'Choose one mode.'; exit 2; fi
if [[ $doctor == yes && $plan == yes ]]; then echo "Choose --plan or --doctor." >&2; exit 2; fi
echo "$platform: mise; JDK 8, 17 (global), 25; Maven 3.6.3; Node 24; Python 3.14; Go."
if [[ $sdk_only == no ]]; then
  echo 'Git, GitHub CLI (gh), Starship, Codex CLI, Claude Code, Antigravity CLI (agy).'
  echo 'Base apps: magpie, Sublime Text, Chrome, Ghostty.'
  if [[ $platform == Darwin ]]; then echo 'macOS: PlistEdit Pro, Oh My Zsh, Mole.app, OrbStack, Apple Command Line Tools.'; else echo 'Linux: Bash.'; fi
  if [[ $platform == Linux ]] && command -v apt-get >/dev/null; then echo 'APT: refresh package index and install missing base packages, including openssh-server.'; fi
fi
if [[ $desktop == yes && $platform == Darwin ]]; then echo 'macOS personal: Mos, WeType (replace ABC when permitted), ClashMac.'; fi
if [[ $desktop == yes ]]; then echo 'Personal: Another Redis Desktop Manager, DBX, Obsidian, VS Code, Toolbox, Claude Desktop, Antigravity Desktop, T3 Code, Zulip, Bruno, Zed, Tailscale and platform-specific apps.'; fi
[[ $plan == no ]] || exit 0
if [[ $platform == Darwin ]]; then
  arch=$(uname -m)
  case $arch in
    arm64) brew_path=/opt/homebrew/bin/brew ;;
    x86_64) brew_path=/usr/local/bin/brew ;;
    *) echo "Unsupported Mac architecture: $arch" >&2; exit 1 ;;
  esac
  brew_url=https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh
  zd=${ZDOTDIR:-$HOME}
fi

developer_tools_ready() {
  xcode-select -p >/dev/null 2>&1 &&
    xcrun --sdk macosx --find clang >/dev/null 2>&1 &&
    xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1 &&
    xcrun --find git >/dev/null 2>&1
}

mac_checks() {
  local result=0 url target free last_target=''
  printf 'macOS %s (%s)  Bash %s  Shell %s\n' "$(sw_vers -productVersion)" "$arch" "$BASH_VERSION" "${SHELL:-unknown}"
  if [[ ! -x /bin/zsh || ! -x /bin/bash ]]; then echo '缺少系统 zsh 或 bash。'; result=1; fi
  if [[ $EUID == 0 ]]; then echo '请使用普通账户运行，去掉 sudo。'; result=1; fi
  if [[ ! -x $brew_path && $sdk_only == no ]]; then
    echo '首次安装 Homebrew 将由官方安装程序申请管理员权限并安装命令行工具。'
    if ! id -Gn | grep -qw admin; then echo '提示：当前账户不在 admin 组，请确认有 sudo 权限。'; fi
    if [[ ! -t 0 ]]; then echo '提示：首次安装请在 Terminal 中交互运行。'; fi
  fi
  for target in "$HOME" "$sdk_root"; do
    while [[ ! -e $target ]]; do target=${target%/*}; target=${target:-/}; done
    if [[ $last_target == "$target" ]]; then continue; fi
    last_target=$target
    if [[ ! -d $target || ! -w $target ]]; then echo "目录不可写：$target"; result=1; fi
    free=$(df -Pk "$target" | awk 'END {print $4}') || free=''
    if [[ $free =~ ^[0-9]+$ ]]; then
      printf '%s 可用空间 %s GiB\n' "$target" "$((free / 1048576))"
      if (( free < 10485760 )); then echo '提示：可用空间不足 10 GiB，安装多个 SDK 和应用可能失败。'; fi
    fi
  done
  if developer_tools_ready; then echo 'OK  Apple Command Line Tools'; else echo '待准备  Apple Command Line Tools'; fi
  if [[ $doctor == yes && -x $brew_path ]]; then
    if ! "$brew_path" --version; then echo 'Homebrew 已存在但无法运行。'; result=1; fi
  fi
  if [[ $doctor == yes ]]; then
    for target in brew git gh mise starship; do
      if command -v "$target" >/dev/null; then printf '%s → %s\n' "$target" "$(command -v "$target")"; else echo "PATH 中未找到 $target"; fi
    done
    for target in .zprofile .zshenv .zshrc .zlogin; do
      if [[ -f $zd/$target ]] && ! /bin/zsh -fn "$zd/$target"; then echo "请检查 $zd/$target"; result=1; fi
    done
  fi
  for url in "$brew_url" https://github.com/Homebrew/brew https://formulae.brew.sh/; do
    if curl -q -fsSL --proto '=https' --connect-timeout 5 --max-time 12 -o /dev/null "$url"; then
      echo "OK  $url"
    else
      echo "无法访问 ${url}，请检查 DNS、网络或代理。"
      # A failed probe alone should not prevent an install using a mirror or cache.
      if [[ $doctor == yes ]]; then result=1; fi
    fi
  done
  return "$result"
}

if [[ $doctor == yes ]]; then
  if [[ $platform != Darwin ]]; then echo '--doctor is available on macOS.' >&2; exit 2; fi
  mac_checks
  exit 0
fi
if [[ $EUID == 0 ]]; then echo '请去掉 sudo，以目标用户身份运行。' >&2; exit 1; fi
work=$(mktemp -d)
failed=()
manual=()
passed=0
skipped=0
stage='准备安装'
log_file=''
logger_pid=''
finish_install() {
  local status=$?
  set +e
  if [[ $platform == Darwin ]]; then
    printf '\n成功 %d 项，已存在跳过 %d 项，失败 %d 项，需手动处理 %d 项。\n' "$passed" "$skipped" "${#failed[@]}" "${#manual[@]}"
    if (( status != 0 )); then printf '安装未完成，阶段「%s」，退出码 %d。处理后可重跑原命令。\n' "$stage" "$status"; fi
    printf '日志 %s\n' "$log_file"
  fi
  if (( ${#manual[@]} )); then printf 'Manual installation: %s\n' "${manual[@]}"; fi
  if (( ${#failed[@]} )); then printf 'Retry or install manually: %s\n' "${failed[@]}" >&2; fi
  if [[ -n $logger_pid ]]; then
    exec 1>&3 2>&4 3>&- 4>&-
    wait "$logger_pid" || echo '日志写入失败，请检查磁盘空间。' >&2
  fi
  rm -rf "$work"
  exit "$status"
}
trap finish_install EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
if [[ $platform == Darwin ]]; then
  log_dir="$HOME/Library/Logs/workstation-bootstrap"
  mkdir -p "$log_dir"
  log_file=$(mktemp "$log_dir/$(date +%Y%m%d-%H%M%S).XXXXXX")
  # Keep stdin attached to Terminal for Homebrew and sudo. Drain tee before exit.
  mkfifo "$work/output"
  exec 3>&1 4>&2
  tee -a "$log_file" < "$work/output" &
  logger_pid=$!
  exec > "$work/output" 2>&1
  echo "日志 $log_file"
fi

step_result=ok
skip_existing() { step_result=skip; }
run_task() {
  local kind=$1 label=$2 status
  shift 2
  step_result=ok
  stage=$label
  printf '\n[%s] %s\n' "$(date +%T)" "$label"
  if "$@"; then
    if [[ $step_result == skip ]]; then
      skipped=$((skipped+1)); echo "SKIP  $label"
    else
      passed=$((passed+1)); echo "OK  $label"
    fi
  else
    status=$?
    failed+=("$label ($status)")
    echo "FAIL  $label ($status)" >&2
    if [[ $kind == required ]]; then exit 1; fi
  fi
}
step() { run_task optional "$@"; }
required() { run_task required "$@"; }

ensure_developer_tools() {
  if developer_tools_ready; then skip_existing; return; fi
  echo '请在系统弹窗中安装 Apple 命令行工具。完成后会自动继续，无需按回车。'
  xcode-select --install || echo '若已在安装，请等待。若未弹窗，请查看系统设置中的软件更新。'
  local start=$SECONDS
  until developer_tools_ready; do
    if (( SECONDS - start >= 1800 )); then
      echo '等待 30 分钟后开发工具仍未就绪。请检查软件更新或运行 xcode-select --install 后重试。' >&2
      return 1
    fi
    if (( (SECONDS - start) % 60 < 5 )); then echo '等待命令行工具安装，按 Ctrl+C 可中止。'; fi
    sleep 5 || return 1
  done
}

ensure_brew() {
  if [[ ! -x $brew_path ]]; then
    echo '请按 Homebrew 官方提示确认安装。输入密码时终端不会显示字符。'
    download_run "$brew_url" /bin/bash || return $?
  else
    skip_existing
  fi
  [[ -x $brew_path ]] || { echo "未找到 $brew_path" >&2; return 1; }
  local env_script
  env_script=$("$brew_path" shellenv bash) || return 1
  eval "$env_script" || return 1
  [[ $(command -v brew) == "$brew_path" ]] && brew --version || return 1
  mkdir -p "$zd" || return 1
  append_block "$zd/.zprofile" '# workstation-bootstrap Homebrew' <<'ZPROFILE'
if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv zsh)"
elif [[ -x /usr/local/bin/brew ]]; then
  eval "$(/usr/local/bin/brew shellenv zsh)"
fi
ZPROFILE
}

ensure_formula() {
  if [[ -n $(brew list --versions --formula "$1" 2>/dev/null) ]]; then
    skip_existing
  else
    brew install --formula "$1" || return $?
  fi
  "$1" --version
}
download_run() {
  local url=$1 shell=$2
  shift 2
  curl -q --proto '=https' -fsSL --connect-timeout 10 --max-time 180 --retry 3 "$url" -o "$work/installer" &&
    "$shell" "$work/installer" "$@"
}
install_cli() {
  local binary=$1 url=$2 shell=$3
  if command -v "$binary" >/dev/null && "$binary" --version >/dev/null 2>&1; then skip_existing; return; fi
  download_run "$url" "$shell" || return 1
  "$HOME/.local/bin/$binary" --version
}
append_block() {
  local file=$1 marker=${2:-'# workstation-bootstrap'}
  if [[ -f $file ]] && grep -Fxq "$marker" "$file"; then cat >/dev/null; return; fi
  { printf '\n%s\n' "$marker"; cat; } > "$work/block" || return 1
  if [[ $platform == Darwin ]]; then
    if [[ -f $file ]]; then cat "$file" > "$work/check" || return 1; else : > "$work/check"; fi
    cat "$work/block" >> "$work/check" && /bin/zsh -fn "$work/check" || return 1
  fi
  cat "$work/block" >> "$file"
}

export PATH="$HOME/.local/bin:${MISE_SHIMS_DIR:-$MISE_DATA_DIR/shims}:$PATH"
if [[ $platform == Darwin && $sdk_only == no ]]; then
  required '环境检查' mac_checks
  # On a new Mac the Homebrew installer handles CLT itself. For an existing
  # installation, repair CLT before invoking brew.
  if [[ -x $brew_path ]]; then
    required 'Apple Command Line Tools' ensure_developer_tools
    required Homebrew ensure_brew
  else
    required Homebrew ensure_brew
    required 'Apple Command Line Tools' ensure_developer_tools
  fi
  required Git ensure_formula git
  required mise ensure_formula mise
  step 'GitHub CLI' ensure_formula gh
  step Starship ensure_formula starship
elif [[ $sdk_only == yes ]]; then
  required mise mise --version
fi
stage='SDK 配置'
mkdir -p "${sdk_file%/*}" "$sdk_root"
saved_root=$sdk_root
if [[ $sdk_root == "$HOME/"* ]]; then saved_root="~/${sdk_root#"$HOME/"}"; fi
sdk_tmp=$(mktemp "$sdk_file.XXXXXX")
printf '%s\n' "$saved_root" > "$sdk_tmp"
mv -f "$sdk_tmp" "$sdk_file"

# Read the directory as data so custom paths can contain shell metacharacters.
rc="$HOME/.bashrc"
if [[ $platform == Darwin ]]; then rc="${ZDOTDIR:-$HOME}/.zshenv"; fi
mkdir -p "${rc%/*}"
append_block "$rc" '# workstation-bootstrap SDK directory' <<'SDKENV'
if IFS= read -r _ws_sdk < "$HOME/.config/workstation-bootstrap/sdk-root"; then
  case "$_ws_sdk" in '~/'*) _ws_sdk="$HOME/${_ws_sdk#??}" ;; esac
  export MISE_DATA_DIR="$_ws_sdk"
  export PATH="${MISE_SHIMS_DIR:-$MISE_DATA_DIR/shims}:$PATH"
  unset _ws_sdk
fi
SDKENV
# macOS path_helper runs after .zshenv. Restore shim priority after login setup
# when JetBrains captures the environment for a GUI-launched IDE.
if [[ $platform == Darwin ]]; then
  login_rc="${ZDOTDIR:-$HOME}/.zlogin"
  append_block "$login_rc" '# workstation-bootstrap JetBrains SDKs' <<'IDEENV'
if [[ -n ${INTELLIJ_ENVIRONMENT_READER:-} && -n ${MISE_DATA_DIR:-} ]]; then
  typeset -U path
  path=("${MISE_SHIMS_DIR:-$MISE_DATA_DIR/shims}" $path)
  path+=("$HOME/.local/bin" /opt/homebrew/bin /usr/local/bin)
  if (( $+commands[mise] )); then
    if _ws_java=$(cd "$HOME" && mise exec java@temurin-17 -- printenv JAVA_HOME) && [[ -x "$_ws_java/bin/javac" ]]; then
      export JAVA_HOME="$_ws_java"
    fi
    if _ws_maven=$(cd "$HOME" && mise where maven@3.6.3) && [[ -x "$_ws_maven/bin/mvn" ]]; then
      export MAVEN_HOME="$_ws_maven"
    fi
    unset _ws_java _ws_maven
  fi
fi
IDEENV
fi
if [[ $sdk_only == yes ]]; then required SDKs install_sdks; exit 0; fi
if [[ $platform == Linux ]]; then
  if command -v apt-get >/dev/null; then
    sudo apt-get update
    missing=()
    for dep in openssh-server curl ca-certificates git unzip tar xz-utils build-essential procps file; do
      [[ $(dpkg-query -W -f='${db:Status-Status}' "$dep" 2>/dev/null) == installed ]] || missing+=("$dep")
    done
    if (( ${#missing[@]} )); then sudo apt-get install -y "${missing[@]}"; fi
  elif command -v dnf >/dev/null; then
    sudo dnf install -y curl git unzip tar xz gcc gcc-c++ make file procps-ng
  elif command -v pacman >/dev/null; then
    sudo pacman -S --needed --noconfirm curl git unzip tar xz base-devel
  else
    for cmd in curl git unzip tar; do command -v "$cmd" || { echo "Install $cmd and retry"; exit 1; }; done
  fi
  command -v mise >/dev/null || download_run https://mise.run /bin/sh
  if ! gh --version >/dev/null 2>&1; then
    if command -v apt-get >/dev/null && apt-cache show gh >/dev/null 2>&1; then
      step 'GitHub CLI' sudo apt-get install -y gh
    elif command -v pacman >/dev/null; then
      step 'GitHub CLI' sudo pacman -S --needed --noconfirm github-cli
    else
      step 'GitHub CLI' mise use --global gh@latest
    fi
  fi
  mise use --global starship@latest
fi
step SDKs install_sdks

install_plugin_repo() {
  local url=$1 dest=$2 required=$3 staging
  if [[ -s "$dest/$required" ]]; then skip_existing; return; fi
  mkdir -p "${dest%/*}" || return 1
  staging=$(mktemp -d "$dest.part.XXXXXX") || return 1
  git clone --depth=1 "$url" "$staging" && [[ -s "$staging/$required" ]] || return 1
  # Preserve any unfinished or pre-existing directory when repairing an install.
  if [[ -e $dest ]]; then mv "$dest" "$staging.previous" || return 1; fi
  mv "$staging" "$dest"
}
if [[ $platform == Darwin ]]; then
  omz_dir="$HOME/.oh-my-zsh"
  step 'Oh My Zsh' install_plugin_repo https://github.com/ohmyzsh/ohmyzsh.git "$omz_dir" oh-my-zsh.sh
  for plugin in zsh-autosuggestions zsh-syntax-highlighting; do
    step "$plugin" install_plugin_repo "https://github.com/zsh-users/$plugin.git" "$omz_dir/custom/plugins/$plugin" "$plugin.zsh"
  done
  stage='Zsh 配置'
  zd="${ZDOTDIR:-$HOME}"
  mkdir -p "$zd"
  append_block "$zd/.zshenv" <<'ZSH'
typeset -U path
path=("$HOME/.local/bin" $path)
[[ -x /opt/homebrew/bin/brew ]] && path+=(/opt/homebrew/bin)
export PATH
ZSH
  append_block "$zd/.zshrc" <<'ZSH'
export ZSH="$HOME/.oh-my-zsh"
if [[ -r "$ZSH/oh-my-zsh.sh" && -z ${ZSH_CACHE_DIR:-} ]]; then
  ZSH_THEME=""
  plugins=(git)
  [[ -d "$ZSH/custom/plugins/zsh-autosuggestions" ]] && plugins+=(zsh-autosuggestions)
  source "$ZSH/oh-my-zsh.sh"
fi
(( $+commands[mise] )) && eval "$(mise activate zsh)"
(( $+commands[starship] )) && eval "$(starship init zsh)"
if [[ -r "$ZSH/custom/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]] && (( ! $+functions[_zsh_highlight] )); then
  source "$ZSH/custom/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
fi
ZSH
else
  append_block "$HOME/.bashrc" <<'BASHRC'
export PATH="$HOME/.local/bin:$PATH"
command -v mise >/dev/null && eval "$(mise activate bash)"
command -v starship >/dev/null && eval "$(starship init bash)"
BASHRC
fi
step 'Codex CLI' install_cli codex https://chatgpt.com/codex/install.sh /bin/sh
step 'Claude Code' install_cli claude https://claude.ai/install.sh /bin/bash
step 'Antigravity CLI' install_cli agy https://antigravity.google/cli/install.sh /bin/bash
if [[ $platform == Darwin ]]; then
  has_app() {
    local root bundle exe
    for root in /Applications "$HOME/Applications"; do
      bundle="$root/$1.app"
      [[ -r "$bundle/Contents/Info.plist" ]] || continue
      exe=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$bundle/Contents/Info.plist" 2>/dev/null) || continue
      [[ -x "$bundle/Contents/MacOS/$exe" ]] && return 0
    done
    return 1
  }
  cask() {
    if has_app "$2"; then skip_existing; return; fi
    if [[ -n $(brew list --versions --cask "$1" 2>/dev/null) ]]; then
      brew reinstall --cask "$1" || return 1
    else
      brew install --cask "$1" || return 1
    fi
    has_app "$2"
  }
  apps=('plistedit-pro|PlistEdit Pro' 'mole-app|Mole' 'magpie|magpie' 'sublime-text|Sublime Text'
        'google-chrome|Google Chrome' 'orbstack|OrbStack' 'ghostty|Ghostty')
  if [[ $desktop == yes ]]; then
    apps+=('another-redis-desktop-manager|Another Redis Desktop Manager' 'dbx|DBX' 'mos|Mos'
           'antigravity|Antigravity' 'claude|Claude' 'obsidian|Obsidian' 't3-code|T3 Code (Beta)'
           'zed|Zed' 'aldente|AlDente' 'bruno|Bruno' 'zulip|Zulip' 'microsoft-outlook|Microsoft Outlook'
           'chatgpt|ChatGPT' 'visual-studio-code|Visual Studio Code' 'jetbrains-toolbox|JetBrains Toolbox'
           'tailscale-app|Tailscale' 'hapigo|HapiGo')
  fi
  for app in "${apps[@]}"; do step "${app%%|*}" cask "${app%%|*}" "${app#*|}"; done
  if [[ $desktop == yes ]]; then
    setup_wetype() {
      local im='/Library/Input Methods/WeType.app'
      if [[ ! -x "$im/Contents/MacOS/WeType" ]]; then
        if [[ -n $(brew list --versions --cask wetype 2>/dev/null) ]]; then
          brew reinstall --cask wetype || return 1
        else
          brew install --cask wetype || return 1
        fi
      fi
      [[ -x "$im/Contents/MacOS/WeType" ]] || return 1
      # Use the current login session's input-source API. macOS may protect the last layout.
      xcrun clang -x c -framework Carbon -o "$work/wetype-input" - <<'C' || return 1
#include <Carbon/Carbon.h>

static TISInputSourceRef source(CFArrayRef list, CFStringRef id) {
    for (CFIndex i = 0; i < CFArrayGetCount(list); ++i) {
        TISInputSourceRef item = (TISInputSourceRef)CFArrayGetValueAtIndex(list, i);
        CFStringRef key = TISGetInputSourceProperty(item, kTISPropertyInputSourceID);
        if (key && CFEqual(key, id)) return item;
    }
    return NULL;
}

static Boolean enabled(TISInputSourceRef item) {
    return item && TISGetInputSourceProperty(item, kTISPropertyInputSourceIsEnabled) == kCFBooleanTrue;
}

int main(void) {
    CFArrayRef list = TISCreateInputSourceList(NULL, true);
    if (!list) return 1;
    TISInputSourceRef ime = source(list, CFSTR("com.tencent.inputmethod.wetype.pinyin"));
    TISInputSourceRef abc = source(list, CFSTR("com.apple.keylayout.ABC"));
    if (!ime || (!enabled(ime) && TISEnableInputSource(ime) != noErr)) return 1;
    if (!enabled(abc)) return 0;
    if (TISSelectInputSource(ime) != noErr) return 1;
    TISInputSourceRef current = TISCopyCurrentKeyboardInputSource();
    CFStringRef id = current ? TISGetInputSourceProperty(current, kTISPropertyInputSourceID) : NULL;
    if (!id || !CFEqual(id, CFSTR("com.tencent.inputmethod.wetype.pinyin"))) return 1;
    if (TISDisableInputSource(abc) != noErr) return 1;
    CFArrayRef after = TISCreateInputSourceList(NULL, false);
    return !after || source(after, CFSTR("com.apple.keylayout.ABC")) != NULL;
}
C
      if ! "$work/wetype-input"; then
        manual+=('微信输入法 / ABC：在系统设置 → 键盘 → 文本输入 → 编辑中添加并选用微信输入法，再选 ABC 点减号。若减号不可用，保留 ABC。若微信输入法尚未出现，可注销再登录后重跑。')
      fi
    }
    step 'WeType' setup_wetype
    install_clashmac() (
      has_app ClashMac && return 0
      local version=27.1.9 digest=32479cca305b0e1477450b02233d18e75c162a9b98e8ea0a1077329d64dc07d7
      local root=/Applications stage bundle target
      [[ -w $root || -e "$root/ClashMac.app" ]] || root="$HOME/Applications"
      mkdir -p "$root" || return 1
      target="$root/ClashMac.app"
      stage=$(mktemp -d "$root/.clashmac.XXXXXX") || return 1
      trap 'rm -rf "$stage"' EXIT
      curl --proto '=https' -fsSL --retry 3 "https://github.com/666OS/ClashMac/releases/download/$version/ClashMac-$version.zip" -o "$work/ClashMac.zip" &&
        (cd "$work" && printf '%s  ClashMac.zip\n' "$digest" | shasum -a 256 -c -) &&
        ditto -x -k "$work/ClashMac.zip" "$stage" || return 1
      bundle="$stage/ClashMac.app"
      [[ -x "$bundle/Contents/MacOS/ClashMac" ]] || return 1
      if [[ -e $target ]]; then mv "$target" "$root/ClashMac.incomplete.${stage##*.}" || return 1; fi
      mv "$bundle" "$target" && has_app ClashMac
    )
    step 'ClashMac' install_clashmac
    has_app 'Hillstone Secure Connect' || manual+=('Hillstone Secure Connect: select the client for your VPN gateway.')
    if [[ $(uname -m) == arm64 ]]; then
      if [[ ! -x /usr/local/sbin/edge || ! -x /usr/local/sbin/supernode ||
            ( ! -e /dev/tap0 && ! -d /Library/Extensions/tap.kext ) ]]; then
        step 'n2n Apple Silicon' download_run https://github.com/ZephyrCICD/n2n/releases/download/v3.0.0-m1.5/install-n2n-macos-arm64.sh /bin/bash
      else
        step 'n2n Apple Silicon' skip_existing
      fi
      [[ -e /dev/tap0 ]] || manual+=('n2n: review TAP driver approval in System Settings, then restart if requested.')
    fi
  fi
else
  install_antigravity_desktop() {
    local arch=$1 build=2.38.0-4725664708952064
    local base="${XDG_DATA_HOME:-$HOME/.local/share}" pkg="$work/antigravity"
    local dest="$base/workstation-bootstrap/antigravity-$build"
    if [[ ! -x "$dest/Antigravity" ]]; then
      curl --proto '=https' -fsSL --retry 3 \
        "https://storage.googleapis.com/antigravity-public/antigravity-hub/$build/linux-$arch/Antigravity.tar.gz" \
        -o "$work/antigravity.tar.gz" || return 1
      mkdir -p "$pkg" "${dest%/*}" &&
        tar -xzf "$work/antigravity.tar.gz" --strip-components=1 -C "$pkg" &&
        [[ -x "$pkg/Antigravity" ]] && mv -T "$pkg" "$dest" || return 1
    fi
    mkdir -p "$base/applications" || return 1
    printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Antigravity' \
      "Exec=\"$dest/Antigravity\"" 'Categories=Development;' > "$base/applications/google-antigravity.desktop"
  }
  if [[ $desktop == yes ]]; then
    case $(uname -m) in
      x86_64) step 'Antigravity Desktop' install_antigravity_desktop x64 ;;
      aarch64|arm64) step 'Antigravity Desktop' install_antigravity_desktop arm ;;
      *) manual+=('Antigravity Desktop: https://antigravity.google/download') ;;
    esac
    install_claude_desktop() {
      local key=/usr/share/keyrings/claude-desktop-archive-keyring.asc
      [[ $(dpkg-query -W -f='${db:Status-Status}' claude-desktop 2>/dev/null) == installed ]] && return 0
      curl --proto '=https' -fsSL --retry 3 https://downloads.claude.ai/claude-desktop/key.asc -o "$work/claude-key.asc" &&
        sudo install -m 644 "$work/claude-key.asc" "$key" &&
        printf 'deb [signed-by=%s] https://downloads.claude.ai/claude-desktop/apt/stable stable main\n' "$key" \
          | sudo tee /etc/apt/sources.list.d/claude-desktop.list >/dev/null &&
        sudo apt-get update && sudo apt-get install -y claude-desktop
    }
    if (source /etc/os-release &&
        { [[ $ID == ubuntu ]] && dpkg --compare-versions "$VERSION_ID" ge 22.04 ||
          [[ $ID == debian ]] && dpkg --compare-versions "$VERSION_ID" ge 12; } &&
        [[ $(dpkg --print-architecture) =~ ^(amd64|arm64)$ ]]); then
      step 'Claude Desktop' install_claude_desktop
    else
      manual+=('Claude Desktop Linux beta requires Ubuntu 22.04+ or Debian 12+ on x64/arm64: https://claude.com/download')
    fi
    if ! command -v tailscale >/dev/null; then step Tailscale download_run https://tailscale.com/install.sh /bin/sh; fi
    manual+=('Hillstone Secure Connect: select the official Linux client for your VPN gateway.')
  fi
  if ! command -v flatpak >/dev/null; then
    if command -v apt-get >/dev/null; then step Flatpak sudo apt-get install -y flatpak
    elif command -v dnf >/dev/null; then step Flatpak sudo dnf install -y flatpak
    elif command -v pacman >/dev/null; then step Flatpak sudo pacman -S --needed --noconfirm flatpak
    fi
  fi
  if command -v flatpak >/dev/null; then
    step Flathub flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
  fi
  apps=(com.sublimetext.three)
  if [[ $(uname -m) == x86_64 ]]; then apps+=(com.google.Chrome); else manual+=('Chrome: check Google Linux support for this CPU.'); fi
  if [[ $desktop == yes ]]; then apps+=(com.obsidian.md dev.zed.Zed com.usebruno.Bruno org.zulip.Zulip com.visualstudio.code com.jetbrains.Toolbox); fi
  for app in "${apps[@]}"; do
    flatpak info "$app" >/dev/null 2>&1 && continue
    step "$app" flatpak install --user -y flathub "$app"
  done
  if [[ $desktop == yes ]] && ! flatpak info com.dbxio.dbx >/dev/null 2>&1; then
    install_dbx() {
      flatpak remote-add --user --if-not-exists flatpark https://dl.flatpark.org/flatpark.flatpakrepo &&
        flatpak install --user -y flatpark com.dbxio.dbx
    }
    step DBX install_dbx
  fi
  case $(uname -m) in
    x86_64) mag_arch=amd64; t3_arch=x86_64 ;;
    aarch64|arm64) mag_arch=arm64; t3_arch=arm64 ;;
    *) mag_arch=; t3_arch= ;;
  esac
  release_binary() {
    local name=$1 url=$2
    command -v "$name" >/dev/null && return 0
    mkdir -p "$HOME/.local/bin" &&
      curl --proto '=https' -fsSL --retry 3 "$url" -o "$work/$name" &&
      install -m 755 "$work/$name" "$HOME/.local/bin/.$name.new" &&
      mv -f "$HOME/.local/bin/.$name.new" "$HOME/.local/bin/$name"
  }
  if [[ -n $mag_arch ]]; then
    step magpie release_binary magpie "https://github.com/yetone/magpie-releases/releases/latest/download/magpie-linux-$mag_arch"
    if [[ $desktop == yes ]]; then
      step 'Another Redis Desktop Manager' release_binary another-redis-desktop-manager \
        "https://github.com/qishibo/AnotherRedisDesktopManager/releases/download/v1.7.4/Another-Redis-Desktop-Manager-linux-1.7.4-$t3_arch.AppImage"
    fi
    [[ $desktop == no ]] || step 'T3 Code' release_binary t3-code "https://github.com/pingdotgg/t3code/releases/latest/download/T3-Code-$t3_arch.AppImage"
  else
    manual+=('T3 Code and magpie: check upstream builds for this CPU')
    [[ $desktop == no ]] || manual+=('Another Redis Desktop Manager: check upstream builds for this CPU')
  fi
  if ! command -v ghostty >/dev/null; then
    if command -v pacman >/dev/null; then step Ghostty sudo pacman -S --needed --noconfirm ghostty
    elif command -v apt-cache >/dev/null && apt-cache show ghostty >/dev/null 2>&1; then step Ghostty sudo apt-get install -y ghostty
    else manual+=('Ghostty: https://ghostty.org/docs/install/binary'); fi
  fi
fi
stage='检查安装结果'
if [[ $platform == Darwin ]]; then
  required '验证 Zsh 配置' /bin/zsh -fn "$zd/.zshrc"
  if (( ${#failed[@]} )); then exit 1; fi
  echo '请新开一个终端窗口，使配置生效。'
else
  if (( ${#failed[@]} )); then exit 1; fi
  echo 'Open a new Bash session.'
fi
