#!/usr/bin/env bash
# Portable bootstrap for macOS and Linux. Compatible with Bash 3.2.
set -eu -o pipefail

install_sdks() (
  # Resolve the global selection outside any checkout with a project override.
  cd "$HOME" || return 1
  mise install java@zulu-8 java@temurin-25 || return 1
  mise use --global java@temurin-17 maven@3.6.3 node@24 python@3.14 || return 1
  mise reshim || return 1
  local version
  for version in zulu-8 temurin-17 temurin-25; do
    mise exec "java@$version" -- javac -version || return 1
  done
  local current
  current=$(mise exec -- javac -version 2>&1) || return 1
  case "$current" in *"javac 17."*) ;; *) echo "Expected JDK 17, got $current" >&2; return 1 ;; esac
  mise exec -- mvn -v && mise exec -- node --version && mise exec -- python --version
)

plan=no
desktop=no
sdk_only=no
for arg in "$@"; do
  case "$arg" in
    --plan) plan=yes ;;
    --desktop) desktop=yes ;;
    --sdk-only) sdk_only=yes ;;
    *) echo "Usage: bash install.sh [--plan] [--desktop | --sdk-only]" >&2; exit 2 ;;
  esac
done
platform=$(uname -s)
case "$platform" in Darwin|Linux) ;; *) echo "Use install.ps1 on Windows."; exit 2 ;; esac
if [[ $sdk_only == yes && $desktop == yes ]]; then echo 'Choose one mode.'; exit 2; fi
echo "$platform: mise; JDK 8, 17 (global), 25; Maven 3.6.3; Node 24; Python 3.14."
if [[ $sdk_only == no ]]; then echo 'Git, Oh My Zsh, Starship, zoxide, Codex CLI, Claude Code, Antigravity CLI (agy).'; fi
if [[ $platform == Darwin && $sdk_only == no ]]; then
  echo 'Mole CLI (mo).'
  if [[ $desktop == yes ]]; then echo 'Mole for Mac (Mole.app).'; fi
fi
if [[ $desktop == yes ]]; then echo 'Install desktop applications including Antigravity Desktop and Claude Desktop.'; fi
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
  [[ -x "$HOME/.local/bin/$binary" ]] || download_run "$url" "$shell" || return 1
  "$HOME/.local/bin/$binary" --version
}

if [[ $platform == Darwin ]]; then
  brew_path=/opt/homebrew/bin/brew
  [[ $(uname -m) == arm64 ]] || brew_path=/usr/local/bin/brew
  if [[ ! -x $brew_path ]]; then download_run https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh /bin/bash; fi
  eval "$("$brew_path" shellenv)"
  brew install git mise starship zoxide
  step 'Mole CLI' brew install --formula mole
else
  if command -v apt-get >/dev/null; then
    sudo apt-get update
    sudo apt-get install -y curl ca-certificates git zsh unzip tar xz-utils
  elif command -v dnf >/dev/null; then
    sudo dnf install -y curl git zsh unzip tar xz
  elif command -v pacman >/dev/null; then
    sudo pacman -S --needed --noconfirm curl git zsh unzip tar xz
  else
    for cmd in curl git zsh unzip tar; do command -v "$cmd" || { echo "Install $cmd and retry"; exit 1; }; done
  fi
  command -v mise >/dev/null || download_run https://mise.run /bin/sh
  mise use --global starship@latest zoxide@latest
fi
step SDKs install_sdks

omz_dir="$HOME/.oh-my-zsh"
if [[ ! -e "$omz_dir/oh-my-zsh.sh" ]]; then
  step 'Oh My Zsh' git clone --depth=1 https://github.com/ohmyzsh/ohmyzsh.git "$omz_dir"
fi
for plugin in zsh-autosuggestions zsh-syntax-highlighting; do
  dir="$omz_dir/custom/plugins/$plugin"
  [[ -d "$dir" ]] || step "$plugin" git clone --depth=1 "https://github.com/zsh-users/$plugin.git" "$dir"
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
command -v mise >/dev/null && eval "$(mise activate bash)"
command -v starship >/dev/null && eval "$(starship init bash)"
BASHRC
fi
step 'Codex CLI' install_cli codex https://chatgpt.com/codex/install.sh /bin/sh
step 'Claude Code' install_cli claude https://claude.ai/install.sh /bin/bash
step 'Antigravity CLI' install_cli agy https://antigravity.google/cli/install.sh /bin/bash
if [[ $desktop == yes && $platform == Darwin ]]; then
  for app in mole-app antigravity claude ghostty obsidian t3-code zed magpie aldente bruno zulip microsoft-outlook chatgpt orbstack visual-studio-code jetbrains-toolbox; do
    step "$app" brew install --cask "$app"
  done
elif [[ $desktop == yes ]]; then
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
  case $(uname -m) in
    x86_64) step 'Antigravity Desktop' install_antigravity_desktop x64 ;;
    aarch64|arm64) step 'Antigravity Desktop' install_antigravity_desktop arm ;;
    *) manual+=('Antigravity Desktop: https://antigravity.google/download') ;;
  esac
  install_claude_desktop() {
    local key=/usr/share/keyrings/claude-desktop-archive-keyring.asc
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
  if ! command -v flatpak >/dev/null; then
    if command -v apt-get >/dev/null; then step Flatpak sudo apt-get install -y flatpak
    elif command -v dnf >/dev/null; then step Flatpak sudo dnf install -y flatpak
    elif command -v pacman >/dev/null; then step Flatpak sudo pacman -S --needed --noconfirm flatpak
    fi
  fi
  if command -v flatpak >/dev/null; then
    step Flathub flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
  fi
  for app in com.obsidian.md dev.zed.Zed com.usebruno.Bruno org.zulip.Zulip com.visualstudio.code com.jetbrains.Toolbox; do
    step "$app" flatpak install --user -y flathub "$app"
  done
  case $(uname -m) in
    x86_64) mag_arch=amd64; t3_arch=x86_64 ;;
    aarch64|arm64) mag_arch=arm64; t3_arch=arm64 ;;
    *) mag_arch=; t3_arch= ;;
  esac
  release_binary() {
    local name=$1 url=$2
    mkdir -p "$HOME/.local/bin" &&
      curl --proto '=https' -fsSL --retry 3 "$url" -o "$work/$name" &&
      install -m 755 "$work/$name" "$HOME/.local/bin/$name"
  }
  if [[ -n $mag_arch ]]; then
    step magpie release_binary magpie "https://github.com/yetone/magpie-releases/releases/latest/download/magpie-linux-$mag_arch"
    step 'T3 Code' release_binary t3-code "https://github.com/pingdotgg/t3code/releases/latest/download/T3-Code-$t3_arch.AppImage"
  else
    manual+=('T3 Code and magpie: check upstream builds for this CPU')
  fi
  manual+=('Ghostty: https://ghostty.org/docs/install/binary')
fi
if (( ${#manual[@]} )); then printf 'Manual installation: %s\n' "${manual[@]}"; fi
if (( ${#failed[@]} )); then printf 'Retry or install manually: %s\n' "${failed[@]}" >&2; exit 1; fi
echo 'Open a new shell. Run zsh for the configured Zsh prompt.'
