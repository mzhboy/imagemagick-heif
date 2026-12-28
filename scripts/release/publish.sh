#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

printf '%s\n' 'Release publishing is gated until all 12 build targets and their artifact tests pass.' >&2
exit 1
