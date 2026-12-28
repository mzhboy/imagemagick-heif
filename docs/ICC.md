# ICC color management

The Linux musl static build links Little CMS 2.20 statically. ImageMagick reports the `lcms` delegate, and the executable supports explicit external ICC profile paths without requiring a profile directory or coder modules.

`scripts/verify/verify-icc.sh` first checks that the executable reports the `lcms` delegate. The Linux build then runs actual transformations with RGB monitor profiles and a CMYK printer profile from the pinned Little CMS testbed:

- RGB profile assignment and preservation.
- RGB-to-RGB conversion between two RGB profiles.
- RGB-to-CMYK conversion.
- CMYK-to-RGB round trip.

The build records the results in `ICC.json`, including the observed colorspaces, depth, and embedded `icc` profile presence. The test profiles come from the pinned lcms2 source archive and are not embedded in the executable or distributed as project profile assets. Q8 builds remain 8-bit; Q16 and Q16-HDRI builds exercise 16-bit transformations.

Bundled standard profiles and their redistribution licenses remain a separate subsequent task. When no explicit profile is supplied, operations that require a profile still need the user to provide one; the single-file guarantee applies to the executable and its linked codecs, not to arbitrary external profile data.
