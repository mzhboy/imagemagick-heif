# Security

## ImageMagick policy

This project follows ImageMagick's upstream security model rather than imposing a stricter build-specific policy. Upstream ImageMagick is open by default ("everything allowed unless denied") so that it works in containers, batch pipelines, and controlled build environments.

Both the Linux single-file builds and the Windows portable packages are compiled with ImageMagick's `--enable-zero-configuration` / `/zeroConfigurationSupport` mode. In this mode ImageMagick embeds its built-in defaults and does not load an external `policy.xml`. The Linux and Windows `magick -version` output reports the `Zero-configuration` feature, and the effective built-in policy follows the upstream empty `<policymap></policymap>` behavior. Packaging upstream license and notice files does not change that runtime behavior.

The Linux build additionally disables loadable coder/filter modules, OpenMP, OpenCL, and external delegates such as XML, SVG, FreeType, OpenEXR, Ghostscript, and WMF. Only statically linked codecs and delegates are available. The Windows build follows ImageMagick's maintained static dependency build and uses static runtime libraries; every executable in the portable package is checked for third-party DLL dependencies.

The Windows package does not include a restrictive `policy.xml` because a zero-configuration binary would not load it. Users who need a custom policy for a deployment should build or configure ImageMagick with external policy loading enabled, or run the supplied executable inside an appropriate sandbox.

## Untrusted input

The default open policy is intended for trusted or controlled environments. Processing untrusted images should be isolated with operating-system sandboxing, resource limits, and, when required, a separately built ImageMagick with an appropriate restrictive policy. This is a deployment responsibility and is not a mandatory release gate for these upstream-default builds.

External command delegates are not required by the verified feature set. On Linux they are disabled at compile time. On Windows, the build follows upstream optional dependency configuration, but PDF/PostScript/SVG and similar external-resource formats are not claimed or release-gated. Do not rely on an external helper executable being installed for any verified format.

## Vulnerability reporting

Report vulnerabilities in the build automation, packaging, or release workflow through this repository's GitHub Security Advisory page rather than a public issue. Report vulnerabilities in ImageMagick itself or in pinned third-party libraries to the corresponding upstream project; include the ImageMagick version reported by `magick -version` and the affected platform/quantum artifact when relevant.

Please include a minimal reproduction, the affected artifact name, and whether the issue occurs with a trusted local file or untrusted input. Do not include secrets or private user images in a report.

## Security update process

When an upstream ImageMagick or dependency security fix is published:

1. Update the pinned source revision and SHA-256 values in the manifests.
2. Rebuild the affected target matrix.
3. Re-run static-link, no-debug, isolated execution, format, ICC, and RAW verification.
4. Publish a new release tag and updated fixed-name assets once all 12 targets pass.

The scheduled `Check upstream` workflow automatically detects non-draft, non-prerelease ImageMagick 7.x releases, synchronizes dependency source commits from ImageMagick's upstream configuration, updates the manifests, commits to `main`, and dispatches a full 12-target stable release with `publish=true`. Dependency sources and checksums remain pinned, x265 remains independently pinned, and no prebuilt dependency binary is consumed. An update is published only after the full build and verification matrix passes.

## Release verification

Release gates check the actual built artifacts: Linux executables are fully static ELF files, Windows packages are extracted and tested in an isolated directory, all packaged executables have no third-party DLL dependencies, and neither format includes PDB or debug files. No separate security-review gate is required when the build follows upstream ImageMagick defaults and the open-policy behavior is documented as above.
