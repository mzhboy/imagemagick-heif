#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

[[ "$#" -ge 1 && "$#" -le 2 ]] || { printf 'Usage: %s BINARY [REPORT_JSON]\n' "$0" >&2; exit 2; }
binary="$1"
report_path="${2:-}"
[[ -f "$binary" ]] || { printf 'File not found: %s\n' "$binary" >&2; exit 1; }

file_description="$(file -b "$binary")"
debug_sections=()
if command -v readelf >/dev/null 2>&1; then
  section_listing="$(readelf -S "$binary" 2>/dev/null || true)"
  while IFS= read -r section_name; do
    [[ -n "$section_name" ]] && debug_sections+=("$section_name")
  done < <(
    grep -Eo '[[:space:]]\.z?debug[^[:space:]]*|[[:space:]]\.gnu_debuglink' <<<"$section_listing" \
      | sed 's/^[[:space:]]*//' || true
  )
fi

debug_info_present="false"
if ((${#debug_sections[@]} > 0)); then
  debug_info_present="true"
fi
if [[ "$file_description" == *"with debug_info"* ]]; then
  debug_info_present="true"
fi

passed="true"
if [[ "$debug_info_present" == "true" ]]; then
  passed="false"
fi

if [[ -n "$report_path" ]]; then
  mkdir -p "$(dirname "$report_path")"
  python3 - "$report_path" "$binary" "$debug_info_present" "$passed" "$file_description" \
    "${debug_sections[@]}" <<'PY'
import json
import sys
from pathlib import Path

report_path = Path(sys.argv[1])
binary = sys.argv[2]
debug_info_present = sys.argv[3] == "true"
passed = sys.argv[4] == "true"
file_description = sys.argv[5]
debug_sections = sys.argv[6:]

report = {
    "schema_version": 1,
    "binary": binary,
    "file_description": file_description,
    "debug_sections": debug_sections,
    "debug_info_present": debug_info_present,
    "pdb_present": False,
    "passed": passed,
}
report_path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY
fi

if [[ "$passed" != "true" ]]; then
  printf 'Debug information found in %s: %s\n' "$binary" "${debug_sections[*]:-file reports debug_info}" >&2
  exit 1
fi

printf 'No debug information detected in %s\n' "$binary"
