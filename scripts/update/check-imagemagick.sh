#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
exec python3 "$repository_root/scripts/update/check-upstream.py" "$@"
