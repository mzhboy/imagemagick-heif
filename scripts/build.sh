#!/usr/bin/env bash
set -euo pipefail

: "${IMAGEMAGICK_VERSION:?}"
: "${IMAGEMAGICK_SOURCE_URL:?}"
: "${IMAGEMAGICK_SOURCE_SHA256:?}"
: "${TARGET_PLATFORM:?}"
: "${TARGET_ARCH:?}"

repository="$PWD"
work="$repository/tmp/build-${IMAGEMAGICK_VERSION}-${TARGET_PLATFORM}-${TARGET_ARCH}${TARGET_LIBC:+-$TARGET_LIBC}"
prefix="$work/delegates"
jobs="${BUILD_JOBS:-2}"
mkdir -p "$work/sources" "$prefix" "$repository/dist"

export CC="${CC:-gcc}" CXX="${CXX:-g++}"
export AR="${AR:-ar}" STRIP="${STRIP:-strip}" OBJDUMP="${OBJDUMP:-objdump}"
if [[ "$TARGET_PLATFORM" == windows && "$TARGET_ARCH" == arm64 ]]; then
  export CC=clang CXX=clang++ AR=llvm-ar STRIP=llvm-strip OBJDUMP=llvm-objdump
fi

# Keep dependency discovery within the libraries built by this script.
export PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig"
export PKG_CONFIG_PATH="$PKG_CONFIG_LIBDIR"
export CFLAGS='-O2 -fPIC'
export CXXFLAGS='-O2 -fPIC'
export CPPFLAGS='-DLIBHEIF_STATIC_BUILD -DLIBDE265_STATIC_BUILD'

download_source() {
  local name="$1" url="$2" checksum="$3"
  curl --fail --location --retry 3 "$url" --output "$work/$name.tar.gz"
  printf '%s  %s\n' "$checksum" "$work/$name.tar.gz" | sha256sum --check -
  mkdir -p "$work/sources/$name"
  tar -xf "$work/$name.tar.gz" --strip-components=1 -C "$work/sources/$name"
}

while IFS=$'\t' read -r name url checksum; do
  download_source "$name" "$url" "$checksum"
done < <(python3 -c '
import json
import sys
sys.stdout.reconfigure(newline="\n")
with open("scripts/dependencies.lock.json") as stream:
    for name, dependency in json.load(stream).items():
        print(name, dependency["url"], dependency["sha256"], sep="\t")
')
download_source imagemagick "$IMAGEMAGICK_SOURCE_URL" "$IMAGEMAGICK_SOURCE_SHA256"

build_dependency() {
  local name="$1" source_subdir="$2"
  shift 2
  cmake -S "$work/sources/$name/$source_subdir" -B "$work/build-$name" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_PREFIX_PATH="$prefix" \
    -DCMAKE_C_FLAGS="$CFLAGS $CPPFLAGS" -DCMAKE_CXX_FLAGS="$CXXFLAGS $CPPFLAGS" \
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 "$@"
  cmake --build "$work/build-$name" --parallel "$jobs"
  cmake --install "$work/build-$name"
}

build_dependency zlib . -DZLIB_BUILD_SHARED=OFF -DZLIB_BUILD_TESTING=OFF
build_dependency jpeg . -DENABLE_SHARED=OFF -DWITH_TURBOJPEG=OFF \
  -DWITH_TOOLS=OFF -DWITH_TESTS=OFF -DWITH_SIMD=OFF
build_dependency png . -DPNG_SHARED=OFF -DPNG_TESTS=OFF -DPNG_TOOLS=OFF
build_dependency webp . -DWEBP_BUILD_ANIM_UTILS=OFF -DWEBP_BUILD_CWEBP=OFF \
  -DWEBP_BUILD_DWEBP=OFF -DWEBP_BUILD_GIF2WEBP=OFF -DWEBP_BUILD_IMG2WEBP=OFF \
  -DWEBP_BUILD_VWEBP=OFF -DWEBP_BUILD_WEBPINFO=OFF -DWEBP_BUILD_WEBPMUX=OFF \
  -DWEBP_BUILD_EXTRAS=OFF
build_dependency tiff . -Dtiff-tools=OFF -Dtiff-tests=OFF -Dtiff-contrib=OFF \
  -Dtiff-docs=OFF -Dcxx=OFF -Djbig=OFF -Dlerc=OFF -Dlzma=OFF \
  -Dzstd=OFF -Dlibdeflate=OFF -Dwebp=OFF
build_dependency de265 . -DENABLE_DECODER=OFF -DENABLE_ENCODER=OFF \
  -DENABLE_SDL=OFF -DENABLE_SIMD=OFF
x265_options=(-DENABLE_SHARED=OFF -DENABLE_CLI=OFF \
  -DENABLE_PIC=ON -DENABLE_ASSEMBLY=OFF -DENABLE_LIBNUMA=OFF \
  -DENABLE_NEON=OFF -DENABLE_NEON_DOTPROD=OFF -DENABLE_NEON_I8MM=OFF \
  -DENABLE_SVE=OFF -DENABLE_SVE2=OFF -DENABLE_HDR10_PLUS=OFF)
# Merge all pixel depths into one static encoder library.
for bits in 10 12 8; do
  high_depth=ON
  main12=OFF
  export_api=OFF
  [[ "$bits" != 8 ]] || { high_depth=OFF; export_api=ON; }
  [[ "$bits" != 12 ]] || main12=ON
  build_dependency x265 source "${x265_options[@]}" \
    -DHIGH_BIT_DEPTH="$high_depth" -DMAIN12="$main12" -DEXPORT_C_API="$export_api" \
    -DLINKED_10BIT=OFF -DLINKED_12BIT=OFF
  cp "$prefix/lib/libx265.a" "$prefix/lib/libx265_main$bits.a"
done
# The 8-bit API selects the additional encoders through their namespaced APIs.
build_dependency x265 source "${x265_options[@]}" \
  -DHIGH_BIT_DEPTH=OFF -DMAIN12=OFF -DEXPORT_C_API=ON \
  -DLINKED_10BIT=ON -DLINKED_12BIT=ON
(
  cd "$prefix/lib"
  printf '%s\n' 'CREATE libx265-combined.a' 'ADDLIB libx265.a' \
    'ADDLIB libx265_main10.a' 'ADDLIB libx265_main12.a' 'SAVE' 'END' | "$AR" -M
  mv libx265-combined.a libx265.a
)
build_dependency heif . -DENABLE_PLUGIN_LOADING=OFF \
  -DWITH_LIBDE265=ON -DWITH_LIBDE265_PLUGIN=OFF \
  -DWITH_X265=ON -DWITH_X265_PLUGIN=OFF \
  -DWITH_AOM_DECODER=OFF -DWITH_AOM_ENCODER=OFF -DWITH_X264=OFF \
  -DWITH_OpenH264_DECODER=OFF -DWITH_LIBSHARPYUV=OFF \
  -DWITH_EXAMPLES=OFF -DWITH_GDK_PIXBUF=OFF -DBUILD_TESTING=OFF \
  -DBUILD_DOCUMENTATION=OFF -DWITH_HEADER_COMPRESSION=OFF

# Include private/transitive dependencies when ImageMagick links static codecs.
pkg_config_binary="$(command -v pkg-config)"
printf '#!/usr/bin/env bash\nexec "%s" --static "$@"\n' "$pkg_config_binary" > "$work/pkg-config-static"
chmod +x "$work/pkg-config-static"
export PKG_CONFIG="$work/pkg-config-static"

configure_options=(
  --prefix=/usr --libdir=/usr/lib --sysconfdir=/usr/etc
  --disable-installed --disable-docs --disable-openmp --disable-dependency-tracking
  --without-modules --without-magick-plus-plus --without-perl --without-x
  --without-autotrace --without-bzlib --without-djvu --without-dps --without-fftw
  --without-flif --without-fpx --without-fontconfig --without-freetype
  --without-gslib --without-gvc --without-dmr --without-jbig --without-jxl
  --without-lcms --without-openjp2 --without-lqr --without-lzma --without-openexr
  --without-pango --without-raqm --without-raw --without-rsvg --without-thorvg
  --without-uhdr --without-wmf --without-xml --without-zip --without-zstd
  --with-heic=yes --with-jpeg=yes --with-png=yes --with-tiff=yes --with-webp=yes
  --with-zlib=yes
)

for variant in Q8 Q16 Q16-HDRI; do
  depth=16
  hdri=no
  [[ "$variant" != Q8 ]] || depth=8
  [[ "$variant" != Q16-HDRI ]] || hdri=yes
  for kind in static-cli shared-runtime; do
    build="$work/imagemagick-$variant-$kind"
    install="$work/install-$variant-$kind"
    mkdir -p "$build"
    linkage=(--enable-shared --disable-static)
    link_flags="-L$prefix/lib"
    make_options=()
    if [[ "$kind" == static-cli ]]; then
      linkage=(--disable-shared --enable-static)
      link_flags+=" -static"
      executable_flags=-all-static
      [[ "$TARGET_PLATFORM" != windows ]] || executable_flags+=' -municode'
      make_options+=("utilities_magick_LDFLAGS=$executable_flags")
    fi
    (
      cd "$build"
      LDFLAGS="$link_flags" "$work/sources/imagemagick/configure" \
        "${configure_options[@]}" "${linkage[@]}" \
        --with-quantum-depth="$depth" --enable-hdri="$hdri"
      make -j"$jobs" "${make_options[@]}"
      make DESTDIR="$install" "${make_options[@]}" install
    )
    python3 "$repository/scripts/package.py" "$install/usr" "$work/sources" \
      "$repository/dist" "$variant" "$kind" "${MINGW_PREFIX:-/usr}"
  done
done

python3 "$repository/scripts/verify.py" "$repository/dist"
