#!/usr/bin/env bash

set -o errexit
set -o nounset
set -o pipefail

usage() {
  cat <<'EOF'
Usage: verify-icc.sh MAGICK_BINARY [--rgb RGB.icc --rgb-alt RGB2.icc --cmyk CMYK.icc] [--output REPORT.json]

Without profile options, verify only that the Little CMS delegate is reported.
With all three profiles, exercise RGB-to-RGB, RGB-to-CMYK, and CMYK-to-RGB
profile transformations and write an optional JSON result report.
EOF
}

binary=""
rgb_profile=""
rgb_alt_profile=""
cmyk_profile=""
report_path=""

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    --rgb) rgb_profile="$2"; shift 2 ;;
    --rgb-alt) rgb_alt_profile="$2"; shift 2 ;;
    --cmyk) cmyk_profile="$2"; shift 2 ;;
    --output) report_path="$2"; shift 2 ;;
    --help) usage; exit 0 ;;
    -*) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
    *)
      [[ -z "$binary" ]] || { printf 'Unexpected argument: %s\n' "$1" >&2; exit 2; }
      binary="$1"
      shift
      ;;
  esac
done

[[ -n "$binary" ]] || { usage >&2; exit 2; }
[[ -x "$binary" ]] || { printf 'Executable not found: %s\n' "$binary" >&2; exit 1; }

version_output="$($binary -version)"
printf '%s\n' "$version_output"
if grep -qi 'lcms' <<<"$version_output"; then
  printf 'Little CMS delegate is reported by ImageMagick\n'
else
  printf 'Little CMS delegate is not reported by this build\n' >&2
  exit 1
fi

configured_profiles=0
[[ -n "$rgb_profile" ]] && configured_profiles=$((configured_profiles + 1))
[[ -n "$rgb_alt_profile" ]] && configured_profiles=$((configured_profiles + 1))
[[ -n "$cmyk_profile" ]] && configured_profiles=$((configured_profiles + 1))

if [[ "$configured_profiles" -ne 0 && "$configured_profiles" -ne 3 ]]; then
  printf 'Provide all of --rgb, --rgb-alt, and --cmyk together\n' >&2
  exit 2
fi

rgb_to_rgb_ok="false"
rgb_to_cmyk_ok="false"
cmyk_to_rgb_ok="false"
profile_preserved_ok="false"
high_precision_ok="false"
test_details="{}"

if [[ "$configured_profiles" -eq 3 ]]; then
  for profile in "$rgb_profile" "$rgb_alt_profile" "$cmyk_profile"; do
    [[ -s "$profile" ]] || { printf 'Profile not found or empty: %s\n' "$profile" >&2; exit 1; }
  done

  temporary_directory="$(mktemp -d)"
  trap 'rm -rf "$temporary_directory"' EXIT
  source_image="$temporary_directory/source.tiff"
  rgb_image="$temporary_directory/rgb.tiff"
  rgb_alt_image="$temporary_directory/rgb-alt.tiff"
  cmyk_image="$temporary_directory/cmyk.tiff"
  roundtrip_image="$temporary_directory/roundtrip.tiff"

  "$binary" -size 64x64 gradient:red-blue -type TrueColor -depth 16 "$source_image"
  "$binary" "$source_image" -profile "$rgb_profile" "$rgb_image"
  "$binary" "$rgb_image" -profile "$rgb_alt_profile" "$rgb_alt_image"
  "$binary" "$rgb_alt_image" -profile "$cmyk_profile" "$cmyk_image"
  "$binary" "$cmyk_image" -profile "$rgb_profile" "$roundtrip_image"

  image_info() {
    "$binary" identify -format '%wx%h|%[colorspace]|%z|%[profiles]' "$1"
  }

  check_image() {
    local path="$1"
    local expected_colorspace="$2"
    local info dimensions colorspace depth profiles
    info="$(image_info "$path")"
    IFS='|' read -r dimensions colorspace depth profiles <<<"$info"
    [[ "$dimensions" == "64x64" ]] || {
      printf 'Unexpected dimensions for %s: %s\n' "$path" "$dimensions" >&2
      exit 1
    }
    if [[ "$expected_colorspace" == "RGB" ]]; then
      [[ "$colorspace" == "sRGB" || "$colorspace" == "RGB" ]] || {
        printf 'Unexpected colorspace for %s: %s\n' "$path" "$colorspace" >&2
        exit 1
      }
    else
      [[ "$colorspace" == "$expected_colorspace" ]] || {
        printf 'Unexpected colorspace for %s: %s\n' "$path" "$colorspace" >&2
        exit 1
      }
    fi
    [[ " $profiles " == *" icc "* ]] || {
      printf 'Embedded ICC profile missing from %s: %s\n' "$path" "$profiles" >&2
      exit 1
    }
    [[ "$depth" =~ ^[0-9]+$ ]] || {
      printf 'Unexpected depth for %s: %s\n' "$path" "$depth" >&2
      exit 1
    }
    printf '%s\n' "$info"
  }

  rgb_info="$(check_image "$rgb_image" RGB)"
  rgb_alt_info="$(check_image "$rgb_alt_image" RGB)"
  cmyk_info="$(check_image "$cmyk_image" CMYK)"
  roundtrip_info="$(check_image "$roundtrip_image" RGB)"

  rgb_to_rgb_ok="true"
  rgb_to_cmyk_ok="true"
  cmyk_to_rgb_ok="true"
  profile_preserved_ok="true"
  rgb_depth="$("$binary" identify -format '%z' "$rgb_image")"
  roundtrip_depth="$("$binary" identify -format '%z' "$roundtrip_image")"
  if ((rgb_depth >= 16)) && ((roundtrip_depth >= 16)); then
    high_precision_ok="true"
  fi
  test_details="{\"rgb\":\"$rgb_info\",\"rgb_alt\":\"$rgb_alt_info\",\"cmyk\":\"$cmyk_info\",\"roundtrip\":\"$roundtrip_info\"}"
  printf 'ICC transformations passed: RGB->RGB, RGB->CMYK, CMYK->RGB\n'
fi

if [[ -n "$report_path" ]]; then
  static_linked="false"
  if command -v file >/dev/null 2>&1; then
    file_description="$(file -b "$binary")"
    if [[ "$file_description" == *"statically linked"* ]]; then
      static_linked="true"
    fi
  fi
  mkdir -p "$(dirname "$report_path")"
  python3 - "$report_path" "$binary" "$static_linked" \
    "$configured_profiles" "$rgb_to_rgb_ok" "$rgb_to_cmyk_ok" \
    "$cmyk_to_rgb_ok" "$profile_preserved_ok" "$high_precision_ok" \
    "$rgb_profile" "$rgb_alt_profile" "$cmyk_profile" "$test_details" <<'PY'
import json
import sys
from pathlib import Path

(
    report_path,
    binary,
    static_linked,
    configured_profiles,
    rgb_to_rgb_ok,
    rgb_to_cmyk_ok,
    cmyk_to_rgb_ok,
    profile_preserved_ok,
    high_precision_ok,
    rgb_profile,
    rgb_alt_profile,
    cmyk_profile,
    test_details,
) = sys.argv[1:]

report = {
    "schema_version": 1,
    "binary": binary,
    "lcms": {
        "enabled": True,
        "static_linked": static_linked == "true",
    },
    "icc": {
        "profile_tests_run": int(configured_profiles) == 3,
        "rgb_to_rgb": rgb_to_rgb_ok == "true",
        "rgb_to_cmyk": rgb_to_cmyk_ok == "true",
        "cmyk_to_rgb": cmyk_to_rgb_ok == "true",
        "profile_preservation": profile_preserved_ok == "true",
        "high_precision_transform": high_precision_ok == "true",
    },
    "profiles": {
        "bundled": [],
        "external_profiles_supported": True,
        "test_profiles": {
            "rgb": rgb_profile or None,
            "rgb_alt": rgb_alt_profile or None,
            "cmyk": cmyk_profile or None,
        },
    },
    "test_details": json.loads(test_details),
}
Path(report_path).write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
PY
fi
