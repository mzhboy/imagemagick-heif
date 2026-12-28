#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

[[ "$#" -eq 1 ]] || { printf 'Usage: %s MAGICK_BINARY\n' "$0" >&2; exit 2; }
binary="$1"
[[ -x "$binary" ]] || { printf 'Executable not found: %s\n' "$binary" >&2; exit 1; }

version_output="$($binary -version)"
printf '%s\n' "$version_output"
if grep -qi 'lcms' <<<"$version_output"; then
  printf 'Little CMS delegate is reported by ImageMagick\n'
else
  printf 'Little CMS delegate is not reported by this build\n' >&2
  exit 1
fi
