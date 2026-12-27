# Project Requirements

- Build ImageMagick with HEIF/HEIC encoding support and publish usable release artifacts through GitHub Actions when the official upstream ImageMagick release changes.
- Publish quantum-depth variants comparable to upstream builds, including Q8, Q16, and Q16-HDRI.
- Keep platform and architecture identifiers explicit in artifact names. Use `x86_64` instead of `x64`, and include a Windows identifier for Windows builds.
- The current initial target is Linux x86_64 with glibc. Do not add macOS runners yet.
- Strip generated executables and shared libraries before packaging.
- Provide both a statically linked ImageMagick command-line binary and separate shared-library artifacts suitable for language bindings such as Python. Include the runtime files and configuration those outputs need, and document external runtime dependencies.
- Release runtime assets only. Exclude source archives and development or documentation files that are not needed to run the delivered binaries or libraries. Keep required license files.
- Keep the repository simple and avoid unnecessary build or release infrastructure.
- Write code and the README in English by default.
