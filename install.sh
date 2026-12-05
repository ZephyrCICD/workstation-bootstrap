#!/usr/bin/env bash
# Portable bootstrap for macOS and Linux. Compatible with Bash 3.2.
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
  mise exec -- mvn -v && mise exec -- node --version && mise exec -- python --version && mise exec -- go version
)

plan=no
desktop=no
sdk_only=no
for arg in "$@"; do
  case "$arg" in
    --plan) plan=yes ;;
    --personal|--desktop) desktop=yes ;;
    --sdk-only) sdk_only=yes ;;
    *) echo "Usage: bash install.sh [--plan] [--personal | --sdk-only]" >&2; exit 2 ;;
  esac
done
platform=$(uname -s)
case "$platform" in Darwin|Linux) ;; *) echo "Use install.ps1 on Windows."; exit 2 ;; esac
if [[ $sdk_only == yes && $desktop == yes ]]; then echo 'Choose one mode.'; exit 2; fi
echo "$platform: mise; JDK 8, 17 (global), 25; Maven 3.6.3; Node 24; Python 3.14; Go."
if [[ $sdk_only == no ]]; then echo 'Git, Oh My Zsh, Starship, zoxide, Codex CLI, Claude Code, Antigravity CLI (agy).'; fi
if [[ $sdk_only == no ]]; then
  echo 'Base apps: magpie, Sublime Text, Chrome, Ghostty.'
  [[ $platform != Darwin ]] || echo 'macOS: Mole.app, OrbStack, Xcode.'
fi
if [[ $desktop == yes && $platform == Darwin ]]; then echo 'macOS personal: ClashMac.'; fi
if [[ $desktop == yes ]]; then echo 'Personal: Obsidian, VS Code, Toolbox, Claude Desktop, Antigravity Desktop, T3 Code, Zulip, Bruno, Zed, Tailscale and platform-specific apps.'; fi
[[ $plan == no ]] || exit 0

if [[ $sdk_only == yes ]]; then install_sdks; exit; fi
if [[ $EUID == 0 ]]; then echo 'Run as the intended desktop user.' >&2; exit 1; fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"
failed=()
manual=()
step() {
  local label=$1
  shift
  if "$@"; then printf 'OK  %s\n' "$label"; else failed+=("$label"); fi
}
download_run() {
  local url=$1 shell=$2
  shift 2
  curl --proto '=https' -fsSL --retry 3 "$url" -o "$work/installer" &&
    "$shell" "$work/installer" "$@"
}
install_cli() {
  local binary=$1 url=$2 shell=$3
  if command -v "$binary" >/dev/null && "$binary" --version >/dev/null 2>&1; then return 0; fi
  download_run "$url" "$shell" || return 1
  "$HOME/.local/bin/$binary" --version
}

if [[ $platform == Darwin ]]; then
  brew_path=/opt/homebrew/bin/brew
  [[ $(uname -m) == arm64 ]] || brew_path=/usr/local/bin/brew
  if [[ ! -x $brew_path ]]; then download_run https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh /bin/bash; fi
  eval "$("$brew_path" shellenv)"
  for formula in git mise starship zoxide; do
    [[ -n $(brew list --versions --formula "$formula" 2>/dev/null) ]] || brew install --formula "$formula"
  done
else
  if command -v apt-get >/dev/null; then
    missing=()
    for dep in curl ca-certificates git zsh unzip tar xz-utils build-essential procps file; do
      [[ $(dpkg-query -W -f='${db:Status-Status}' "$dep" 2>/dev/null) == installed ]] || missing+=("$dep")
    done
    if (( ${#missing[@]} )); then sudo apt-get update && sudo apt-get install -y "${missing[@]}"; fi
  elif command -v dnf >/dev/null; then
    sudo dnf install -y curl git zsh unzip tar xz gcc gcc-c++ make file procps-ng
  elif command -v pacman >/dev/null; then
    sudo pacman -S --needed --noconfirm curl git zsh unzip tar xz base-devel
  else
    for cmd in curl git zsh unzip tar; do command -v "$cmd" || { echo "Install $cmd and retry"; exit 1; }; done
  fi
  if [[ $(uname -m) =~ ^(x86_64|aarch64|arm64)$ ]]; then
    linux_brew=/home/linuxbrew/.linuxbrew/bin/brew
    if ! command -v brew >/dev/null && [[ ! -x $linux_brew ]]; then
      step Homebrew download_run https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh /bin/bash
    fi
    if [[ -x $linux_brew ]]; then eval "$("$linux_brew" shellenv)"; fi
  fi
  command -v mise >/dev/null || download_run https://mise.run /bin/sh
  mise use --global starship@latest zoxide@latest
fi
step SDKs install_sdks

install_plugin_repo() {
  local url=$1 dest=$2 required=$3 staging
  [[ -s "$dest/$required" ]] && return 0
  mkdir -p "${dest%/*}" || return 1
  staging=$(mktemp -d "$dest.part.XXXXXX") || return 1
  git clone --depth=1 "$url" "$staging" && [[ -s "$staging/$required" ]] || return 1
  # Preserve any unfinished or pre-existing directory when repairing an install.
  if [[ -e $dest ]]; then mv "$dest" "$staging.previous" || return 1; fi
  mv "$staging" "$dest"
}
omz_dir="$HOME/.oh-my-zsh"
step 'Oh My Zsh' install_plugin_repo https://github.com/ohmyzsh/ohmyzsh.git "$omz_dir" oh-my-zsh.sh
for plugin in zsh-autosuggestions zsh-syntax-highlighting; do
  step "$plugin" install_plugin_repo "https://github.com/zsh-users/$plugin.git" "$omz_dir/custom/plugins/$plugin" "$plugin.zsh"
done
append_block() {
  local file=$1 marker='# workstation-bootstrap'
  if [[ -f $file ]] && grep -Fxq "$marker" "$file"; then cat >/dev/null; return; fi
  { printf '\n%s\n' "$marker"; cat; } >> "$file"
}
zd="${ZDOTDIR:-$HOME}"
mkdir -p "$zd"
append_block "$zd/.zshenv" <<'ZSH'
typeset -U path
path=("$HOME/.local/bin" "${MISE_DATA_DIR:-$HOME/.local/share/mise}/shims" $path)
[[ -x /opt/homebrew/bin/brew ]] && path+=(/opt/homebrew/bin)
[[ -x /home/linuxbrew/.linuxbrew/bin/brew ]] && path+=(/home/linuxbrew/.linuxbrew/bin)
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
(( $+commands[zoxide] )) && eval "$(zoxide init zsh)"
(( $+commands[starship] )) && eval "$(starship init zsh)"
if [[ -r "$ZSH/custom/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]] && (( ! $+functions[_zsh_highlight] )); then
  source "$ZSH/custom/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
fi
ZSH
if [[ $platform == Linux ]]; then
  append_block "$HOME/.bashrc" <<'BASHRC'
export PATH="$HOME/.local/bin:${MISE_DATA_DIR:-$HOME/.local/share/mise}/shims:$PATH"
[[ ! -x /home/linuxbrew/.linuxbrew/bin/brew ]] || export PATH="$PATH:/home/linuxbrew/.linuxbrew/bin"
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
    has_app "$2" && return 0
    if [[ -n $(brew list --versions --cask "$1" 2>/dev/null) ]]; then
      brew reinstall --cask "$1" || return 1
    else
      brew install --cask "$1" || return 1
    fi
    has_app "$2"
  }
  apps=('mole-app|Mole' 'magpie|magpie' 'sublime-text|Sublime Text'
        'google-chrome|Google Chrome' 'orbstack|OrbStack' 'ghostty|Ghostty')
  if [[ $desktop == yes ]]; then
    apps+=('antigravity|Antigravity' 'claude|Claude' 'obsidian|Obsidian' 't3-code|T3 Code (Beta)'
           'zed|Zed' 'aldente|AlDente' 'bruno|Bruno' 'zulip|Zulip' 'microsoft-outlook|Microsoft Outlook'
           'chatgpt|ChatGPT' 'visual-studio-code|Visual Studio Code' 'jetbrains-toolbox|JetBrains Toolbox'
           'tailscale-app|Tailscale' 'hapigo|HapiGo')
  fi
  for app in "${apps[@]}"; do step "${app%%|*}" cask "${app%%|*}" "${app#*|}"; done
  if ! has_app Xcode; then
    install_xcode() {
      command -v mas >/dev/null || brew install mas || return 1
      mas install 497799835 && has_app Xcode
    }
    step 'Xcode (Mac App Store, sign in and retry if prompted)' install_xcode
  fi
  if [[ $desktop == yes ]]; then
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
    [[ $desktop == no ]] || step 'T3 Code' release_binary t3-code "https://github.com/pingdotgg/t3code/releases/latest/download/T3-Code-$t3_arch.AppImage"
  else
    manual+=('T3 Code and magpie: check upstream builds for this CPU')
  fi
  if ! command -v ghostty >/dev/null; then
    if command -v pacman >/dev/null; then step Ghostty sudo pacman -S --needed --noconfirm ghostty
    elif command -v apt-cache >/dev/null && apt-cache show ghostty >/dev/null 2>&1; then step Ghostty sudo apt-get install -y ghostty
    else manual+=('Ghostty: https://ghostty.org/docs/install/binary'); fi
  fi
fi
if (( ${#manual[@]} )); then printf 'Manual installation: %s\n' "${manual[@]}"; fi
if (( ${#failed[@]} )); then printf 'Retry or install manually: %s\n' "${failed[@]}" >&2; exit 1; fi
echo 'Open a new shell. Run zsh for the configured Zsh prompt.'
