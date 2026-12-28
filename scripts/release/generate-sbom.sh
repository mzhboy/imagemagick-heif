#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

[[ "$#" -eq 1 ]] || { printf 'Usage: %s OUTPUT\n' "$0" >&2; exit 2; }
output="$1"
mkdir -p "$(dirname "$output")"
cat >"$output" <<'JSON'
{
  "spdxVersion": "SPDX-2.3",
  "dataLicense": "CC0-1.0",
  "SPDXID": "SPDXRef-DOCUMENT",
  "name": "imagemagick-static-foundation",
  "documentNamespace": "https://github.com/imagemagick-static/imagemagick-static/sbom/foundation",
  "creationInfo": {
    "creators": ["Tool: imagemagick-static/scripts/release/generate-sbom.sh"]
  },
  "packages": []
}
JSON
printf 'Wrote %s\n' "$output"
