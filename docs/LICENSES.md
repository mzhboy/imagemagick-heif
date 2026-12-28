# Licenses

The repository automation uses the MIT License. ImageMagick and every bundled dependency retain their upstream license terms. `manifests/licenses.yml` is an inventory and is not a substitute for reviewing the license files in each pinned source archive.

Current static builds include dependencies with copyleft terms, notably x265 (GPL-2.0-or-later), libde265 (LGPL-3.0-or-later AND MIT), libheif (LGPL-3.0-only AND MIT), and LibRaw (LGPL-2.1-only OR CDDL-1.0), alongside permissively licensed libraries such as zlib, zstd, libjpeg-turbo, libpng, libtiff, libwebp, libaom, lcms2, Brotli, Highway, libjxl, and OpenJPEG. Statically linking these libraries can create source, notice, license-text, and relinking obligations when binaries are distributed. Review the exact upstream license files and distribution obligations for every pinned revision before publishing a release.
