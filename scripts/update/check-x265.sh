#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
version="$(python3 "$repository_root/scripts/common/dependency-manifest.py" \
  "$repository_root/manifests/dependencies.yml" x265 version)"
printf 'Pinned x265 version: %s\n' "$version"
printf '%s\n' 'The Windows build verifies and builds this pinned dependency before linking HEIC support.'
