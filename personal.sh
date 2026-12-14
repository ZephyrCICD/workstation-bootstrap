#!/usr/bin/env bash
set -eu
dir=$(cd "$(dirname "$0")" && pwd)
# Prefer a matching checkout. A standalone download fetches the shared entry point.
if [[ -r "$dir/install.sh" && -f "$dir/.gitignore" ]] && grep -Fq 'workstation-bootstrap' "$dir/install.sh"; then
  exec bash "$dir/install.sh" --personal "$@"
fi
base=$(mktemp)
trap 'rm -f "$base"' EXIT
curl -q --connect-timeout 10 --max-time 90 --proto '=https' -fsSL --retry 3 https://raw.githubusercontent.com/ZephyrCICD/workstation-bootstrap/main/install.sh -o "$base"
bash "$base" --personal "$@"
