#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 "$repository_root/scripts/validate-manifests.py"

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
