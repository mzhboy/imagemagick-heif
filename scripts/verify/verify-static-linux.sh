#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_directory/../.." && pwd)"
# shellcheck source=../common/logging.sh
source "$repository_root/scripts/common/logging.sh"

[[ "$#" -ge 1 && "$#" -le 2 ]] || die "Usage: $0 MAGICK_BINARY [x86_64|arm64]"
binary="$1"
expected_arch="${2:-}"
[[ -x "$binary" ]] || die "Executable not found: $binary"
require_command file
require_command readelf

file_description="$(file -b "$binary")"
log_info "$file_description"
[[ "$file_description" == *"ELF"* ]] || die "Expected an ELF executable"
[[ "$file_description" == *"statically linked"* ]] || die "Executable is not statically linked according to file"

program_headers="$(readelf -l "$binary")"
if grep -q 'INTERP' <<<"$program_headers"; then
  die "Static executable contains an ELF interpreter"
fi

dynamic_section="$(readelf -d "$binary" 2>&1 || true)"
if grep -q 'Dynamic section' <<<"$dynamic_section"; then
  die "Static executable contains a dynamic section"
fi

if [[ -n "$expected_arch" ]]; then
  machine="$(readelf -h "$binary" | awk -F: '/Machine:/ { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2; exit }')"
  case "$expected_arch" in
    x86_64)
      [[ "$machine" == "Advanced Micro Devices X86-64" ]] || die "Expected x86_64 ELF, got machine: $machine"
      ;;
    arm64)
      [[ "$machine" == "AArch64" ]] || die "Expected AArch64 ELF, got machine: $machine"
      ;;
    *)
      die "Unsupported expected architecture: $expected_arch"
      ;;
  esac
  log_info "Verified ELF machine: $machine"
fi

if command -v ldd >/dev/null 2>&1; then
  ldd_output="$(ldd "$binary" 2>&1 || true)"
  if grep -Eq '=>' <<<"$ldd_output"; then
    die "ldd reports dynamic dependencies for a static executable"
  fi
fi

log_info "Static ELF verification passed for $binary"
