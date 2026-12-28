# Licenses

The repository automation uses the MIT License. ImageMagick and every bundled dependency retain their upstream license terms. `manifests/licenses.yml` is an inventory for traceability and is not a substitute for reviewing the license files in each pinned source archive.

Current static builds include dependencies with copyleft terms, notably x265 (GPL-2.0-or-later), libde265 (LGPL-3.0-or-later AND MIT), libheif (LGPL-3.0-only AND MIT), and LibRaw (LGPL-2.1-only OR CDDL-1.0), alongside permissively licensed libraries such as zlib, zstd, libjpeg-turbo, libpng, libtiff, libwebp, libaom, lcms2, Brotli, Highway, libjxl, and OpenJPEG. Static linking can create source, notice, license-text, and relinking obligations when binaries are distributed.

License handling is best-effort and informational for this build toolchain:

- `manifests/licenses.yml` records dependency names, license identifiers, and source repositories.
- Windows portable packages include ImageMagick's upstream `LICENSE.txt` and `NOTICE.txt` when available.
- A best-effort SPDX SBOM is generated for releases. Missing optional fields do not block publication.
- Distributors should review the exact upstream license files for the pinned revisions they redistribute. A formal legal audit is not required to build or publish a working release; if a licensing concern is discovered after publication, document it and address it in a follow-up build.

The project does not claim that all bundled dependencies are permissive. Users distributing binaries must comply with the applicable upstream license obligations.
