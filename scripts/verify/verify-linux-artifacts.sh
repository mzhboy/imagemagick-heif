#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

[[ "$#" -eq 2 ]] || { printf 'Usage: %s ARTIFACTS_ROOT TARGET_ARCH\n' "$0" >&2; exit 2; }
artifacts_root="$1"
target_arch="$2"
[[ "$target_arch" == "x86_64" || "$target_arch" == "arm64" ]] || {
  printf 'Unsupported target architecture: %s\n' "$target_arch" >&2
  exit 2
}

script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_directory/../.." && pwd)"
work_directory="$repository_root/tmp/retest-linux-$target_arch"
mkdir -p "$work_directory"
export TMPDIR="$work_directory"

shopt -s nullglob
artifact_directories=("$artifacts_root"/imagemagick-linux-"$target_arch"-musl-static-*)
if [[ "${#artifact_directories[@]}" -eq 0 ]]; then
  printf 'No Linux artifacts found for %s under %s\n' "$target_arch" "$artifacts_root" >&2
  exit 1
fi

for artifact_directory in "${artifact_directories[@]}"; do
  [[ -d "$artifact_directory" ]] || continue
  stem="$(basename "$artifact_directory")"
  mapfile -t binaries < <(find "$artifact_directory" -type f -name "$stem" -print)
  if [[ "${#binaries[@]}" -ne 1 ]]; then
    printf 'Expected one executable %s under %s, found %s\n' "$stem" "$artifact_directory" "${#binaries[@]}" >&2
    exit 1
  fi
  binary="${binaries[0]}"

  checksum_file="$(find "$artifact_directory" -type f -name "$stem.sha256" -print -quit)"
  [[ -n "$checksum_file" ]] || { printf 'Missing checksum file for %s\n' "$stem" >&2; exit 1; }
  (
    cd "$(dirname "$checksum_file")"
    sha256sum -c "$(basename "$checksum_file")"
  )
  chmod 0755 "$binary"

  "$script_directory/verify-static-linux.sh" "$binary" "$target_arch"
  "$script_directory/verify-debug-info.sh" "$binary" "$artifact_directory/retest-debug-info.json"
  "$script_directory/verify-single-file.sh" "$binary"
  quantum="${stem##*-static-}"
  python3 "$script_directory/verify-runtime.py" "$binary" \
    --quantum "$quantum" \
    --require-zero-configuration \
    --require-delegate heic \
    --require-delegate jxl \
    --require-delegate lcms \
    --require-delegate raw \
    --require-delegate jp2 \
    --require-format-rw PNG \
    --require-format-rw JPEG \
    --require-format-rw TIFF \
    --require-format-rw WEBP \
    --require-format-rw AVIF \
    --require-format-rw HEIC \
    --require-format-rw HEIF \
    --require-format-rw GIF \
    --require-format-rw JXL \
    --require-format-rw JP2 \
    --require-format-rw J2K \
    --require-format-rw BMP \
    --work-directory "$work_directory" \
    --output "$artifact_directory/retest-RUNTIME.json" >/dev/null
  python3 "$script_directory/verify-formats.py" "$binary" \
    --work-directory "$work_directory" \
    --output "$artifact_directory/retest-FORMATS.json" >/dev/null
  python3 "$script_directory/verify-raw.py" "$binary" "$repository_root/tests/fixtures/raw" \
    --work-directory "$work_directory" \
    --require \
    --output "$artifact_directory/retest-RAW.json" >/dev/null

  icc_report="$(find "$artifact_directory" -type f -name 'ICC.json' -print -quit)"
  [[ -n "$icc_report" ]] || { printf 'Missing ICC.json for %s\n' "$stem" >&2; exit 1; }
  python3 - "$icc_report" <<'PY'
import json
import sys
from pathlib import Path

report = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
if report.get("lcms", {}).get("enabled") is not True:
    raise SystemExit("ICC report does not enable Little CMS")
icc = report.get("icc", {})
for key in ("profile_tests_run", "rgb_to_rgb", "rgb_to_cmyk", "cmyk_to_rgb"):
    if icc.get(key) is not True:
        raise SystemExit(f"ICC report test did not pass: {key}")
PY

  printf 'Re-tested Linux artifact %s\n' "$stem"
done
