#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_directory/../.." && pwd)"

target_arch="${TARGET_ARCH:-x86_64}"
target_libc="${TARGET_LIBC:-musl}"
[[ "$target_arch" == "x86_64" ]] || { printf 'Phase 2 only supports x86_64, got %s\n' "$target_arch" >&2; exit 1; }
[[ "$target_libc" == "musl" ]] || { printf 'Phase 2 requires musl, got %s\n' "$target_libc" >&2; exit 1; }

export TARGET_ARCH="x86_64"
export QUANTUM="Q16"
export IMAGEMAGICK_REF="${IMAGEMAGICK_REF:-7.1.2-39}"
export BUILD_ROOT="${BUILD_ROOT:-$repository_root/build/phase2-linux-x86_64-q16}"

exec "$script_directory/build-linux-static.sh"
