#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./logging.sh
source "$script_directory/logging.sh"

if [[ "$#" -ne 2 ]]; then
  die "Usage: $0 EXPECTED_SHA256 FILE"
fi

expected_sha256="$1"
file_path="$2"
[[ -f "$file_path" ]] || die "File not found: $file_path"

printf '%s  %s\n' "$expected_sha256" "$file_path" | sha256sum --check
log_info "Checksum verified for $file_path"
