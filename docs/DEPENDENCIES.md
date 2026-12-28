# Dependencies

`manifests/dependencies.yml` is the source of truth for dependency versions, source archives, checksums, licenses, and static-linking intent.

The cached archives currently cover zlib, libjpeg-turbo, libpng, libtiff, libwebp, libde265, libheif, and x265. Little CMS, JPEG XL, and LibRaw are recorded as planned dependencies until their exact source revisions and checksums are verified.

No prebuilt binary is treated as a dependency source.
