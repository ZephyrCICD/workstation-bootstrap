#!/bin/bash
set -eu
if [[ $(uname -s) != Darwin ]]; then echo 'macOS only.' >&2; exit 2; fi
if (( $# == 0 )); then
  printf '%s\n' '1. 只检查环境' '2. 预览完整清单' '3. 安装基础环境' '4. 安装基础环境和个人软件' '其他输入退出'
  read -r -p '请选择 1–4：' choice || exit 0
  case "$choice" in
    1) set -- --doctor ;;
    2) set -- --personal --plan ;;
    3) set -- ;;
    4) set -- --personal ;;
    *) exit 0 ;;
  esac
fi
dir=$(cd "$(dirname "$0")" && pwd)
if [[ -r $dir/install.sh && -f $dir/.gitignore ]] && grep -Fq workstation-bootstrap "$dir/install.sh"; then
  exec /bin/bash "$dir/install.sh" "$@"
fi
file=$(mktemp)
trap 'rm -f "$file"' EXIT
curl -q --proto '=https' -fsSL --retry 3 --connect-timeout 10 --max-time 90 https://raw.githubusercontent.com/ZephyrCICD/workstation-bootstrap/main/install.sh -o "$file"
/bin/bash "$file" "$@"
