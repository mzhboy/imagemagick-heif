#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

[[ "$#" -ge 2 ]] || { printf 'Usage: %s OUTPUT FILE...\n' "$0" >&2; exit 2; }
output="$1"
shift
mkdir -p "$(dirname "$output")"
sha256sum "$@" >"$output"
printf 'Wrote %s\n' "$output"
