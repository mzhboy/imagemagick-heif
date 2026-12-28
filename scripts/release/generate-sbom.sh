#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

[[ "$#" -ge 1 && "$#" -le 2 ]] || { printf 'Usage: %s OUTPUT [TAG]\n' "$0" >&2; exit 2; }
script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
output="$1"
shift
args=("$output")
if [[ "$#" -eq 1 ]]; then
  args+=(--tag "$1")
fi
python3 "$script_directory/generate-sbom.py" "${args[@]}"
printf 'Wrote %s\n' "$output"
