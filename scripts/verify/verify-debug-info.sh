#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

[[ "$#" -eq 1 ]] || { printf 'Usage: %s BINARY\n' "$0" >&2; exit 2; }
binary="$1"
[[ -f "$binary" ]] || { printf 'File not found: %s\n' "$binary" >&2; exit 1; }

if command -v readelf >/dev/null 2>&1; then
  if readelf -S "$binary" | grep -Eq '[[:space:]]\.debug[^]]*|[[:space:]]\.zdebug[^]]*'; then
    printf 'Debug sections found in %s\n' "$binary" >&2
    exit 1
  fi
fi

case "$(file -b "$binary")" in
  *"with debug_info"*) printf 'Debug information found in %s\n' "$binary" >&2; exit 1 ;;
esac
printf 'No debug information detected in %s\n' "$binary"
