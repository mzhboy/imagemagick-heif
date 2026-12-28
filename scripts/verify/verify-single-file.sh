#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

[[ "$#" -eq 1 ]] || { printf 'Usage: %s MAGICK_BINARY\n' "$0" >&2; exit 2; }
binary="$1"
[[ -x "$binary" ]] || { printf 'Executable not found: %s\n' "$binary" >&2; exit 1; }

temporary_directory="$(mktemp -d)"
trap 'rm -rf "$temporary_directory"' EXIT
cp "$binary" "$temporary_directory/magick"
unset MAGICK_HOME MAGICK_CONFIGURE_PATH MAGICK_CODER_MODULE_PATH MAGICK_FILTER_MODULE_PATH
(
  cd "$temporary_directory"
  ./magick -version
  ./magick -size 32x32 xc:skyblue smoke.png
  ./magick identify smoke.png
)
printf 'Single-file runtime smoke test passed for %s\n' "$binary"
