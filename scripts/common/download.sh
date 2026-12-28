#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

download_file() {
  local url="$1"
  local destination="$2"
  mkdir -p "$(dirname "$destination")"
  curl --fail --location --retry 3 --retry-delay 2 --output "$destination" "$url"
}

verify_sha256() {
  local expected="$1"
  local file="$2"
  printf '%s  %s\n' "$expected" "$file" | sha256sum --check --status
}
