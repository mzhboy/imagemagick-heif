#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
"$repository_root/scripts/validate.sh"
"$repository_root/scripts/release/generate-release-tag.sh" >/dev/null
printf 'Foundation smoke tests passed\n'
