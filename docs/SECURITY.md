# Security

## Linux zero-configuration policy

The Linux builds use ImageMagick 7.1.2-39's upstream `--enable-zero-configuration` option. In this mode ImageMagick defines `MAGICKCORE_ZERO_CONFIGURATION_SUPPORT`, and `AcquirePolicyCache()` loads the built-in `ZeroConfigurationPolicy` from `MagickCore/policy-private.h`. That upstream policy is an empty `<policymap></policymap>`, and an external `policy.xml` is not loaded.

The build reduces the available attack surface by disabling loadable modules, OpenMP, OpenCL, and external delegates such as XML, SVG, FreeType, OpenEXR, Ghostscript, and WMF. Only the codecs compiled into the executable are available: PNG, JPEG, TIFF, WebP, AVIF, HEIC, HEIF, GIF, JPEG XL, JPEG 2000, RAW/LibRaw, and Little CMS are linked in directly. This is not a substitute for a restrictive ImageMagick policy: the current zero-configuration binaries do not enforce policy.xml resource or delegate limits, and RAW/JPEG XL/JPEG 2000 decoders process complex untrusted input.

The project does not add flags that disable a previously configured policy in order to make a format work. The empty policy is a documented behavior of the upstream zero-configuration build mode. Do not process untrusted input with these binaries without independent sandboxing until an embedded restrictive policy mechanism is implemented and tested.

## Release review

ImageMagick policy resources, delegate configuration, and verification reports must be reviewed before a release is advertised as safe for untrusted input.
