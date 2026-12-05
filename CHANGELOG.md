# Changelog

This file records the user-visible and architecturally relevant changes of
Fre3nder releases. Technical documentation describes the current system rather
than preserving release-specific acceptance checklists.

## 2026.6

Fre3nder 2026.6 is the **Maintenance & Stability Release**.

### X2000 and print stack

- Moved the X2000 kernel to Linux 7.3.7. The Fre3nder changes include corrected
  SMP CPU accounting, L2 cache invalidation for DMA, partition sizing after
  the GPT end adjustment, per-controller MSC clock selection, and serialized
  UART PIO and console access.
- Updated Buildroot to 2025.02.20 LTS, including Python 3.12.16 and Linux
  6.6.162 userspace headers. The MIPS toolchain and ABI contracts are unchanged.
- Updated Klipper to the v0.14.0 release with the existing F005 and X2000
  integration patches. The F005 candidate build uses the final 2026.6 runtime
  version and retains the Stock-compatible bootloader identity.
- Fre3nder system updates automatically install the embedded F005 firmware
  when a supported predecessor is detected, before starting Klipper.
- Added the matching 0.20 mm OrcaSlicer Standard process preset.

### Maintenance and applications

- Added browser downloads for verified backups during OTA preparation.
- The factory seed now upgrades an installed official Fre3nderScreen when the
  seed has a higher release serial. Display selection and application data are
  preserved, and removed optional apps stay removed.
- Fre3nderScreen's macro name and play icon share a larger touch target. Long
  names use up to two display lines, and the full name is used for macro
  execution and visibility settings.
- The companion app recipes prepare Fre3nderScreen 2026.4, Moonraker
  `73e8d79` with metadata parsing and Spoolman fixes, Fluidd 1.38.1, and
  OctoApp 3.2.5.
- Refreshed the Apprise notification wheel in Moonraker and the Certifi,
  dnspython and pyasn1 wheels in OctoApp for security fixes.
- Updated the RootFS packages to Tornado 6.5.8, urllib3 2.8.0 and pyasn1 0.6.5.
  Backported Pillow fixes for PSD tile bounds and APNG memory allocation.

## 2026.5

### Installation and storage

- Added an expert Stock-to-Fre3nder installation path with USB storage
  preparation, read-only preflight and verified inactive-slot deployment.
- Added migration of SYS and HOME to internal eMMC on the reference
  Ender-3 V3 KE. After the initial WLAN and SSH import, the saved HOME profile
  supports boot and network access without a USB stick. A USB provisioning
  volume can supply temporary settings for a single boot.
- Added verified HOME and SYS backups with USB, HOME and browser download
  options where supported by the frontend. Saved provisioning credentials
  are excluded from ordinary HOME backup archives.

### Maintenance and applications

- Added opt-in Maintenance web administration with a pairing flow, system
  details, signed app management and manual A/B OTA updates.
- Moved Moonraker to an official signed system app. Boot recovers its cached
  package after a SYS reset and reconciles newer signed image seeds by release
  serial. Fre3nderScreen remains an independently updated Factory app.
- Added optional signed repository update discovery and downloads for apps.
- Updated the Factory app to Fre3nderScreen 2026.3 with LVGL 9.6, local system
  management and persistent IANA timezone settings. The local display has
  native VT handoff and a diagnostic console.

### Printer and build

- Added reference Klipper filament-change and print-resume workflows. Recovery
  homing remains opt-in after validation of the homing point and travel paths.
- Updated the X2000 baseline to Linux 6.6.162, Buildroot 2025.02.19 and Greenlet
  3.5.6. The patched Buildroot and Klipper host MCU identify as Fre3nder.
- Added a release build entry point, component provenance checks and isolated
  build inputs. The system exposes the Fre3nder identity in `os-release`,
  the console banner and the shell prompt.

### Reference-device evidence

- A separate resume run completed the eMMC migration after the regular write
  run stopped on HOME copy verification. The reference printer subsequently
  booted with SYS and HOME on eMMC and connected to WLAN and SSH with the USB
  stick and USB LAN adapter removed.

## 2026.4 - 2026-10-02

Fre3nder 2026.4 is the **Managed Platform** release.
The release scope ID is `managed-platform`. It builds on `2026.2`
(`usable-system`) and `2026.3` (`independent-kernel-stack`) with managed
lifecycles for platform updates, applications, display frontends,
backup/recovery, and separately controlled host and MCU firmware.

### Added

- Added signed Ed25519 `.ota` platform packages and an explicit `fre3nder ota`
  transaction: verify, preflight, backup-plan, backup, confirm, inactive-slot
  write, readback, activation preparation, and separately requested reboot.
  Persistent activation handoff and post-boot validation record the intended
  target's known-good state.
- Added standalone `fre3nder backup create` for HOME and SYS, with mandatory
  archive size/SHA-256 verification before success. Runtime USB supports VFAT,
  exFAT, ext4, and NTFS3; HOME backups require backup-capable USB storage, while
  SYS may also be saved in HOME. OTA binds explicit backup selections and
  verified archives to its transaction and rechecks them before later stages.
- Added signed `.fre3app` packages with publisher trust management and
  verify/install/update/remove/list/status operations. Exact installed packages
  are cached in root-managed `/home/.fre3nder/packages/` and verified again to
  reconstruct application runtime after SYS reset without a network download.
- Added Display Frontend API v1 and explicit display frontend selection. The
  platform discovers and grants framebuffer, touch, optional backlight, and
  beeper access to the selected unprivileged application.
- Added a verified Fre3nderScreen factory-app seed and resumable first-install
  bootstrap. Completed bootstrap preserves later removal and display choices;
  a newer OTA seed does not automatically replace an installed application.

### Changed

- Platform updates preserve HOME and reset the SYS overlay only on the intended
  target boot. Deployment can prepare, verify, and activate the inactive A/B
  kernel/RootFS pair; normal OTA requires the pair together and keeps F005
  firmware management separate.
- Made the kernel slot-neutral by removing embedded p7/p8 root boot arguments;
  A/B root selection belongs to the boot chain and deployment lifecycle. Linux
  remains `6.6.157`, with Fre3nder result tree
  `fd3535dcfe9b4adca5c2e77f10b7672ae6a0a786`; Buildroot remains `2025.02.18`.
- Refreshed upstream Klipper to
  `7bc4d09465d31cd30fc0822e8d0abe02cc8c547f`, with Python dependencies
  greenlet `3.3.2` and cffi `2.1.1`. Refreshed Moonraker to
  `9e676eba6b02661a4dfa3ec6e7ac3f3504498e6d` without dependency changes.
- Moved Fluidd from the legacy application installer to signed `.fre3app`
  management. Its static payload is packaged rather than downloaded at install;
  Fluidd updates use the package lifecycle instead of a Moonraker Fluidd updater
  fragment. Existing legacy fragments require a separate controlled migration.
- Replaced embedded GuppyScreen with independently versioned Fre3nderScreen
  `2026.2`, delivered as a signed display application. Release and optional
  Development app pipelines remain separate from platform mode; a release
  platform cannot contain a Development factory app.
- Run Klipper, Moonraker, and the camera streamer as the unprivileged `fre3nder`
  user with the required device and DNS access. The camera default is
  1920x1080 at 30 fps.
- Centralized productive source pins in `configs/x2000/sources.json`. Build
  manifests record version, stage, `managed-platform` scope, hashes, and source,
  component, and composition provenance, with separate release/Development modes.
- Corrected the OrcaSlicer profile to set `G90` and `M83` explicitly in start
  and end G-code and select the Moonraker printer agent.

### Security and safety

- OTA checks the actual inactive-slot partition identity before payload writes,
  including partition numbers, sizes, common backing device, and available
  partition labels. Production writes require block devices and cannot fall
  back to regular files. Activation requires successful payload readback.
- Kept the existing Qualified F005 firmware as the host release's MCU target.
  New Candidates are Development-only, hardware-unqualified, and never
  automatically promoted. An exact current target permits normal Klippy start;
  exact Stock uses the existing controlled transition; a Qualified predecessor
  requires an explicit update; unknown identities fail closed. Failed MCU writes
  are not automatically retried.
- MCU transitions enforce known source/target identity and UART handoff
  invariants. The operator must ensure no print or intentional heating before
  manual transitions and before startup/reboot that may trigger the persistent
  Stock auto-transition opt-in; the implementation does not infer those states.
- Accepted Moonraker's upstream behavior that an already trusted connection
  retains authorization after a failed credential attempt. Invalid nonblank API
  keys remain invalid with API-key authentication enabled; existing
  `trusted_clients` remain the authorization boundary.

### Compatibility and qualification limits

- Historical hardware qualification remains evidence for its recorded bytes
  and paths, not blanket qualification of current release artifacts. It does
  not automatically qualify the refreshed Klipper/Moonraker runtimes, signed
  Fluidd migration, or current Fre3nderScreen release package. The recorded
  Development Screen factory-app qualification is separate from that package.
- The complete current release-to-release OTA flow is not established as
  hardware-qualified. Automatic failed-boot rollback and restoration of the
  exact previous SYS overlay are not guaranteed. Initial OTA supports the
  existing external ext4 SYS/HOME persistence model.
- HOME/SYS archives are not a complete Point-of-Return backup or an automatic
  full-system restore. Bounded historical recovery and MCU transition results
  do not qualify a general coordinated Stock return; the complete external
  Windows/Cloner restoration remains execution-unverified on the reference
  system.

## 2026.3 - 2026-09-20

Fre3nder 2026.3 completes the transition away from the vendor kernel. The
release scope ID is `independent-kernel-stack`; its final tag points to commit
`883010c7bca32aef165dd6b7fe1c3892ce025b4b`.
The released X2000 kernel starts from official Linux stable `v6.6.157` and
applies an ordered, provenance-separated five-patch Fre3nder X2000 hardware
support series. Applied in order, that series reproduces the exact
`40d8b5cee4341505c12373e9bb1386e80241f0d6` source tree already exercised as
`6.6.157-fre3nder`.

User-facing printer behavior is intentionally largely unchanged. The release
changes the kernel ownership and maintenance boundary.

The `2026.3` hardware qualification is scoped to the new kernel host baseline
and the exercised boot, network, and SSH path. It does not by itself re-qualify
previously qualified display/touch, camera, ADXL/Input Shaper, GuppyScreen, or
complete-print flows on `6.6.157-fre3nder`.

### Changed

- Replaced the productive Ingenic/Creality-derived `6.6.18-rt23` kernel basis
  with official Linux stable `v6.6.157` plus the ordered Fre3nder X2000
  hardware-support patch series. Historical Ingenic kernel/SDK material remains
  migration provenance only and is no longer a productive kernel source.
- Removed the PREEMPT_RT/RT23 dependency. The resulting
  `6.6.157-fre3nder` host baseline was exercised on the investigated reference
  Ender-3 V3 KE through kernel boot, network, and SSH. The qualified deployment
  updated p6 only, reused the existing Fre3nder p8, left Stock p5 and p7
  unchanged, and retained working administrative access.
- Split the retained X2000 support by provenance into explicit platform,
  display, touch, WLAN, and Fre3nder board-integration layers while preserving
  the exact previously qualified result tree.
- Made the kernel baseline independently maintainable from official Linux
  stable so future `6.6.y` updates can be ported incrementally against the
  documented Fre3nder patch series.

## 2026.2 - 2026-09-14

The usable-system scope is implemented and hardware-qualified on the
investigated reference system. The integrated release-mode `2026.2.a` candidate
at commit `885706f121c76190d6d74177ffac3895cd58c78d` qualified the core system;
later current-main testing completed the persistence failure cases, Fluidd
control and uninstall, and the redistributable WLAN source path. Those later
results are not retroactive properties of the historical candidate artifacts.
The release scope ID is `usable-system`.
The final `2026.2` release was built, validated, and tagged from commit
`fcabe6089dba72ded7c256b8550ea65bc7a34ec6`.

### Added

- Added an immutable SquashFS plus writable OverlayFS runtime, with separate
  system persistence and `/home` userdata and volatile `/run` and `/tmp`.
  Missing or invalid persistence now fails closed into an immutable diagnostic
  boot without formatting, repair, or fallback to Stock data partitions. The
  normal, reset, recovery, and all four missing/invalid system and userdata
  cases are hardware-qualified.
- Added a marker-authorized system-overlay reset that preserves `/home`, plus a
  verified recovery path that recreates the persistence filesystems and restores
  userdata from backup.
- Added the generic `fre3nder install|uninstall|status|restore` managed-
  application layer and a frontend-neutral web service. Fluidd is the qualified
  reference frontend; installation, explicit restore, reboot persistence,
  printer control, and uninstall are hardware-qualified. Compatible alternative
  frontends remain possible but were not part of this release's hardware
  qualification.
- Added a pinned Moonraker baseline with its runtime dependencies, API and
  WebSocket integration, persistent configuration, and recovery after a system-
  overlay reset. The integrated lifecycle is hardware-qualified.
- Added the native GuppyScreen local interface with framebuffer output, touch,
  backlight control, standby/wake, touch feedback, and Moonraker integration. A
  real print started from GuppyScreen completed successfully on the reference
  system.
- Added qualified UVC camera integration through the frontend-neutral web path.
- Added the Linux host-MCU and onboard ADXL345 path, including hardware-qualified
  input shaping, and an OrcaSlicer profile for the Ender-3 V3 KE.

### Changed

- Split the X2000 build into dedicated Buildroot, kernel, Moonraker, and
  GuppyScreen component builders under the top-level release orchestrator.
  Component artifacts and final composition carry reproducible identities,
  hashes, and provenance and are validated before consumption.
- Moved the RootFS to Buildroot 2025.02 LTS and qualified the concrete
  Buildroot 2025.02.18 userspace and kernel toolchains as part of the integrated
  candidate.
- Replaced the proprietary Stock `mcu_util` dependency in the Fre3nder path with
  the open F005 transition implementation while keeping MCU flashing separate
  from normal build and deployment.
- Replaced the WLAN BYOF input with redistributable linux-firmware `20250211`
  firmware and CLM data plus the unmodified BSD-3-Clause Radxa AZW372 NVRAM.
  The exact three inputs and their resulting kernel and RootFS integration are
  hardware-qualified together for WLAN; Bluetooth is not qualified.
- Relicensed project-authored productive Fre3nder material to
  `AGPL-3.0-or-later`. Project-authored research material remains MIT-licensed,
  and third-party material retains its own license.

## 2026.1 - 2026-08-29

First printable networked open-host release.
The reference-system first-print scope was recorded as
**`2026.1 FUNCTIONALLY ACHIEVED: 2026-08-29.`** before the final tag.
The release scope ID is `first-printable-networked-open-host`; the final tag
points to commit `27194a4f583243d87eb0c01dd3df5596e548e536`. Its scope
required an open-host boot, functioning CPU/SMP and filesystem, at least one
qualified administrative network path with stable IP configuration, reliable
SSH administration and persistent SSH host identity, network and SSH usable
after normal reboot, and a real Mainline-F005 print without Stock Klippy.
Moonraker, Mainsail, local display/touch, camera, ADXL/Input Shaper,
Bluetooth, consumer installation, automatic updates, and a
hardware-qualified Stock return were
outside that release scope.

### Added

- Established the reproducible X2000 Linux host on the Ingenic 6.6.18-rt23
  kernel basis with an immutable SquashFS RootFS and an A/B-compatible Slot-B
  development path.
- Integrated upstream Klipper with the open, hardware-qualified F005 MCU port
  and configuration. The first complete Fre3nder print without Stock Klippy
  finished successfully on the investigated reference system.
- Added the bounded A/B selector and early rollback path while preserving the
  Stock slots. Manual power-cycle recovery was qualified; uninterrupted
  software-only Fre3nder-to-Stock handoff remained later work.
- Added the production administrative network path with USB provisioning,
  Ethernet-first operation, SDIO WLAN fallback, public-key Dropbear SSH,
  interactive shell access, persistent host identity, and access after a normal
  Fre3nder reboot.
- Completed the Point-of-Return foundations: validated backups, protected
  device identity and factory data, documented eMMC boot configuration, archived
  recovery material, and a documented external return-to-Stock route. The full
  external recovery procedure remained execution-unverified.

The untagged `2026.1.a` milestone on 2026-08-23 first demonstrated the open
X2000 Slot-B boot, RootFS, WLAN, and SSH path. It was a development milestone,
not a separate final release.
