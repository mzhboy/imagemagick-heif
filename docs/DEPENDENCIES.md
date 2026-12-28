# Dependencies

`manifests/dependencies.yml` is the source of truth for dependency versions, source archives, checksums, licenses, and static-linking intent.

The dependency manifest includes a pinned x265 4.4 source archive for the Windows HEVC encoder path. The Windows phase-2 build verifies that archive and links the resulting static library into libheif. Little CMS, JPEG XL, and LibRaw are recorded as planned dependencies until their exact source revisions and checksums are verified.

No prebuilt binary is treated as a dependency source.
