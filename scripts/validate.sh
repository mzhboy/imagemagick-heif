#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if command -v python3 >/dev/null 2>&1; then
  python_command="$(command -v python3)"
elif command -v python >/dev/null 2>&1; then
  python_command="$(command -v python)"
else
  printf 'Python 3.12 or newer is required\n' >&2
  exit 1
fi
"$python_command" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 12) else 1)' || {
  printf 'Python 3.12 or newer is required\n' >&2
  exit 1
}
"$python_command" "$repository_root/scripts/validate-manifests.py"
"$python_command" -m compileall -q "$repository_root/scripts"

if command -v shellcheck >/dev/null 2>&1; then
  mapfile -t shell_scripts < <(find "$repository_root/scripts" -type f -name '*.sh' -print)
  if ((${#shell_scripts[@]})); then
    shellcheck -x -e SC1091 "${shell_scripts[@]}"
  fi
fi

if command -v actionlint >/dev/null 2>&1; then
  actionlint "$repository_root/.github/workflows"/*.yml
fi

printf 'Repository validation passed\n'
