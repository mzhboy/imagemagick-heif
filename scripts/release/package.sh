#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

[[ "$#" -eq 3 ]] || { printf 'Usage: %s BINARY PLATFORM QUANTUM\n' "$0" >&2; exit 2; }
binary="$1"
platform="$2"
quantum="$3"
[[ -f "$binary" ]] || { printf 'Binary not found: %s\n' "$binary" >&2; exit 1; }
[[ "$quantum" == "Q8" || "$quantum" == "Q16" || "$quantum" == "Q16-HDRI" ]] || { printf 'Invalid quantum: %s\n' "$quantum" >&2; exit 1; }

output_name="imagemagick-${platform}-static-${quantum}"
if [[ "$platform" == windows-* ]]; then
  output_name+='.7z'
  command -v 7z >/dev/null 2>&1 || { printf '7z is required for Windows packaging\n' >&2; exit 1; }
  7z a -t7z "$output_name" "$binary" >/dev/null
else
  cp "$binary" "$output_name"
  chmod +x "$output_name"
fi
printf '%s\n' "$output_name"
