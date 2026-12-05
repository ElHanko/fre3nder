# Public release versioning

Fre3nder uses `YEAR.RELEASE[.PATCH][.STAGE]`, not SemVer. `YEAR` is a
four-digit calendar-year line; `RELEASE` is a positive numeric public counter
that restarts at 1 each year. `PATCH` is an optional positive numeric
maintenance-release counter. An omitted patch is represented as patch `0` in
build metadata; `.0` is not a valid version suffix, so `2026.4` remains the
canonical base release and `2026.4.1` is its first maintenance release. Numeric
components omit leading zeroes.

The optional stage is `a` (alpha), `b` (beta), or `rc` (release candidate).
It can follow a base or maintenance version. A version without a stage is final.

The repository-root [`VERSION`](../VERSION) is the canonical project version
for a checkout and its artifacts. A release tag uses exactly that string,
without a `v` prefix. Use tags and the [changelog](../CHANGELOG.md) to identify
published releases.

Build manifests record `version`, numeric `release_year`, `release_number`,
and `release_patch`, normalized `release_stage` (`alpha`, `beta`, `rc`, or
`final`), and `release_scope`. Built RootFS images expose the project version
at `/usr/share/fre3nder/VERSION`. Order versions by numeric year, release, and
patch, then by stage alpha, beta, release candidate, and final; do not compare
the strings lexicographically.

Identify artifacts by their build manifest, project commit and checksums.
The [source manifest](../configs/x2000/sources.json) records the current Kernel,
Buildroot and application source pins.

Installable applications are versioned and signed as `.fre3app` packages
independently of the platform build commit. The exact installed package is
cached under `/home/.fre3nder/packages/` for offline recovery; see the
[application contract](fre3app.md).

## Operating-system identity

On the printer, read `/usr/share/fre3nder/VERSION` or `/etc/os-release` for the
installed platform version. The console banner, Management API, Maintenance
UI and OTA use the same platform version.

The RootFS sets `NAME=FRE3NDER` and `ID=fre3nder`. The interactive login
prompt displays `FRE3NDER`, while `hostname` reports `fre3nder`.
`uname -r` reports the separate Linux kernel version with the
`-fre3nder` suffix.
