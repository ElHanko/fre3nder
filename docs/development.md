# Developing Fre3nder

Work from a repository checkout. Build and runtime inputs are in `build/`,
`configs/`, `patches/` and `scripts/`. Fixtures are in `tests/` and source
pins are in [`configs/x2000/sources.json`](../configs/x2000/sources.json).
See [`AGENTS.md`](../AGENTS.md) for development rules and approval requirements.

## Typical iteration

1. Edit the relevant source or configuration and check it with `sh -n` for
   shell scripts or the matching fixture in `tests/`. Examples include
   `tests/test-x2000-storage`, `tests/test-x2000-backup` and
   `tests/test_fre3nder_package_core.py`.
2. Select the [build scope](build.md#partial-builds-and-reuse) for the affected
   component. Check the resulting manifest, effective configuration, checksums
   and access paths before the [read-only deployment preflight](installation.md#before-staging).
3. Before editing runtime files or restarting services on the printer, check
   that `/run/fre3nder-root/status` contains `active`. Reproduce any changes
   intended for release in the repository inputs.

Package recipes and signing live in `fre3nder-apps`. See [applications](apps.md)
for the platform lifecycle, [versioning](versioning.md) for release numbers and
[research](../research/README.md) for device investigations and qualification records.
