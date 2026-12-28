#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_directory/../.." && pwd)"
# shellcheck source=../common/logging.sh
source "$repository_root/scripts/common/logging.sh"

[[ "$#" -eq 1 ]] || die "Usage: $0 MAGICK_BINARY"
binary="$1"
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

log_info "Static ELF verification passed for $binary"
