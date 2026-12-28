#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_directory/../.." && pwd)"
# shellcheck source=../common/logging.sh
source "$repository_root/scripts/common/logging.sh"

source_directory="${SOURCE_DIRECTORY:-$repository_root/tmp/dependencies}"
prefix_directory="${PREFIX_DIRECTORY:-$repository_root/build/prefix}"
mkdir -p "$prefix_directory"

log_info "Dependency build orchestration is intentionally explicit in Phase 1"
log_info "Source cache: $source_directory"
log_info "Install prefix: $prefix_directory"
for archive in "$source_directory"/*.tar.gz; do
  [[ -f "$archive" ]] || continue
  log_info "Found cached source archive: $(basename "$archive")"
done

cat <<'EOF'
No dependency is compiled automatically by this foundation command.
Use build-cmake-static.sh for each verified source tree and record the result in the build report.
EOF
