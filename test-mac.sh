#!/bin/bash
# Run the macOS installer with a disposable home and stubbed installers.
set -eu -o pipefail
cd "$(dirname "$0")"
[[ $(uname -s) == Darwin && $EUID != 0 ]] || { echo 'Run on macOS as a regular user.'; exit 2; }
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export HOME="$root/home with spaces" TMPDIR="$root" PATH="$root/bin:/usr/bin:/bin:/usr/sbin:/sbin"
unset MISE_DATA_DIR MISE_SHIMS_DIR ZDOTDIR
mkdir -p "$HOME" "$root/bin"
# Keep absolute paths, simulated apps, timeouts and the CLI package manager inside the fixture.
sed -e 's|/opt/homebrew|$TMPDIR/brew|g' -e 's|/usr/local/bin/brew|$TMPDIR/brew/bin/brew|g' \
  -e 's|for root in /Applications|for root in "$TMPDIR/Applications"|' \
  -e 's/SECONDS - start >= 1800/SECONDS - start >= 0/' install.sh > "$root/timeout.sh"
sed 's/SECONDS - start >= 0/SECONDS - start >= 1800/' "$root/timeout.sh" > "$root/install.sh"
cat > "$root/bin/mock" <<'MOCK'
#!/bin/bash
set -eu
name=${0##*/}
echo "$name $*" >> "$TMPDIR/events"
case $name in
  curl)
    [[ ! -e $TMPDIR/offline ]] || exit 6
    while [[ $1 != -o ]]; do shift; done
    [[ $2 != /dev/null ]] || exit 0
    cat > "$2" <<'INSTALLER'
set -eu
[[ ! -e $TMPDIR/abort ]] || exit 42
mkdir -p "$TMPDIR/brew/bin"
ln -s "$TMPDIR/bin/mock" "$TMPDIR/brew/bin/brew"
INSTALLER
    ;;
  xcode-select) [[ $1 == --install || -e $TMPDIR/ready ]] ;;
  sleep) touch "$TMPDIR/ready" ;;
  brew)
    case $1 in
      shellenv) echo 'export PATH="$TMPDIR/brew/bin:$PATH"' ;;
      list) [[ $3 != --formula || ! -e "$TMPDIR/$4" ]] || echo "$4 1.0" ;;
      install)
        [[ ! -e "$TMPDIR/fail-$3" ]] || exit 7
        if [[ $2 == --formula ]]; then touch "$TMPDIR/$3"; fi ;;
    esac ;;
  git)
    if [[ $1 == clone ]]; then
      case $3 in *ohmyzsh.git) target=oh-my-zsh.sh ;; *) target=${3##*/}; target=${target%.git}.zsh ;; esac
      echo ok > "$4/$target"
    fi ;;
  mise) case "$*" in where*) exit 1 ;; *mvn*) echo 'Apache Maven 3.6.3 (test)' ;; *javac*) echo 'javac 17.0.1' ;; esac ;;
esac
MOCK
chmod +x "$root/bin/mock"
for name in git gh mise starship xcode-select xcrun sleep curl codex claude agy; do ln -s mock "$root/bin/$name"; done
# Mark all cask apps present except Ghostty, which must fail and be retried.
sed -i '' '/^  has_app() {/a\
    [[ $1 != Ghostty || -e $TMPDIR/ghostty ]]; return
' "$root/install.sh"
run_case() {
  local expected=$1 status=0
  shift
  "$@" > "$root/out" 2>&1 </dev/null || status=$?
  if [[ ${VERBOSE:-} == yes ]]; then cat "$root/out"; fi
  if [[ $status != "$expected" ]]; then cat "$root/out"; echo "Expected $expected, got $status"; exit 1; fi
}
run_case 0 /bin/zsh -f "$root/install.sh" --plan
run_case 0 /bin/bash personal.sh --plan
run_case 0 ./setup-new-mac.command --personal --plan
run_case 2 /bin/bash "$root/install.sh" --sdk-root relative
run_case 0 /bin/bash "$root/install.sh" --doctor
touch "$root/offline"
run_case 1 /bin/bash "$root/install.sh" --doctor
[[ -z $(ls -A "$HOME") ]]
mv "$root/offline" "$root/abort"
run_case 1 /bin/bash "$root/install.sh"
grep -q 'FAIL  Homebrew (42)' "$root/out"
[[ ! -e $HOME/.zshenv && ! -e $HOME/.zprofile ]]
mv "$root/abort" "$root/fail-mise"
run_case 1 /bin/bash "$root/timeout.sh"
grep -q 'FAIL  Apple Command Line Tools' "$root/out"
[[ ! -e $HOME/.zshenv ]]
run_case 1 /bin/bash "$root/install.sh"
grep -q 'FAIL  mise' "$root/out"
[[ -e $root/ready && ! -e $HOME/.zshenv ]]
mv "$root/fail-mise" "$root/fail-starship"
run_case 1 /bin/bash "$root/install.sh" --sdk-root "$HOME/other SDKs"
grep -q 'FAIL  Starship' "$root/out"
grep -q 'OK  SDKs' "$root/out"
grep -q 'FAIL  ghostty' "$root/out"
touch "$root/ghostty"
mv "$root/fail-starship" "$root/restored"
run_case 0 /bin/bash "$root/install.sh"
grep -q 'SKIP  ghostty' "$root/out"
grep -q 'OK  Starship' "$root/out"
grep -Fqx '~/other SDKs' "$HOME/.config/workstation-bootstrap/sdk-root"
run_case 0 /bin/bash "$root/install.sh" --sdk-only
[[ $(grep -c '^# workstation-bootstrap Homebrew' "$HOME/.zprofile") == 1 ]]
[[ $(grep -c '^# workstation-bootstrap$' "$HOME/.zshrc") == 1 ]]
[[ $(grep -c '^# workstation-bootstrap SDK directory' "$HOME/.zshenv") == 1 ]]
grep -q 'FAIL  Homebrew (42)' "$HOME/Library/Logs/workstation-bootstrap/"*
echo 'Mac bootstrap tests passed.'
