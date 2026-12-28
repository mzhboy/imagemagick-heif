#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
dependency_count="$(grep -c '^  [[:alnum:]][^:]*:$' "$repository_root/manifests/dependencies.yml")"
printf 'Pinned dependency entries: %s\n' "$dependency_count"
