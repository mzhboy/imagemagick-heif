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
chmod +x "$temporary_directory/magick"
run_isolated() {
  env -i \
    PATH=/usr/bin:/bin \
    HOME="$temporary_directory" \
    TMPDIR="$temporary_directory" \
    "$@"
}
(
  cd "$temporary_directory"
  run_isolated ./magick -version
  run_isolated ./magick -list format >/dev/null
  run_isolated ./magick -size 32x32 xc:skyblue smoke.png
  run_isolated ./magick identify smoke.png
)
printf 'Single-file runtime smoke test passed for %s\n' "$binary"
