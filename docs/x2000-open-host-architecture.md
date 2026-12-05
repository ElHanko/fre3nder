# Open X2000 host architecture

## Decision

Fre3nder runs on the X2000 as an embedded printer host. Slots A and B can both
boot Fre3nder, and updates are staged in the inactive slot. The
[recovery guide](recovery.md) covers restoring Stock from the preserved material.

```text
X2000 BootROM / stock-compatible lower boot boundary
        |
        v
LTS-oriented Linux kernel + board Device Tree
        |
        v
minimal Buildroot root filesystem
        |
        +-- network and SSH
        +-- upstream Klipper -> /dev/ttyS1 -> Mainline F005
        +-- upstream Moonraker -> open Web UI
        +-- touchscreen UI
        +-- USB UVC -> V4L2 /dev/videoX -> localhost MJPEG streamer
        |              -> Lighttpd /webcam/ -> Moonraker webcam -> Fluidd
        +-- upstream Linux Host MCU -> ADXL345 / Input Shaper
        `-- controlled image-based updates
```

This target does not require preserving Creality UI services, WebRTC,
AI middleware, `cam_app`, or proprietary binary extensions. It requires their
needed printer-facing functions to have open replacements.

## Current qualification boundary

The [source manifest](../configs/x2000/sources.json) records the Kernel and
patch pins. See the [hardware contract](x2000-hardware-contract.md) for the
supported reference system and [research](../research/README.md) for tested
artifacts.

## Stock and Fre3nder MCU mode switching

The F005 has one firmware application shared by both host slots. Its firmware
must match the operating system selected at boot. Use [F005 switching](f005-mcu-switching.md)
and [recovery](recovery.md) to coordinate host and MCU changes.

## Persistence ownership boundary

SYS holds the writable OverlayFS and boot-control records. HOME holds user
data mounted at `/home`. The runtime selects an ext4 pair on USB or, after
migration, on internal eMMC p9/p10. See [storage layout](storage-layout.md#fre3nder-persistence-roles)
for backend discovery and [OTA](ota.md#persistent-activation-handoff) for
targeted SYS resets.

Within userdata, `/home/fre3nder/printer_data` owns persistent printer-facing
state. The current Klipper integration uses `printer_data/config/printer.cfg`
as its runtime configuration source and `printer_data/logs/klippy.log` as its
persistent log. A missing `printer.cfg` is seeded once from the immutable
`/usr/share/fre3nder/defaults/printer.cfg`; an existing userdata configuration
is not overwritten. Fre3nder-owned device-management metadata is kept separate
under `/home/fre3nder/.fre3nder`, currently including the persistent Dropbear
host identity under `.fre3nder/ssh`. Moonraker code and pure-Python dependencies
are installed from the signed system app into the Package-Core-managed runtime;
its printer-facing userdata remains in `printer_data`.

Merge required sections from the [reference configuration](configuration.md#configure-the-printer)
into an existing `printer.cfg` when needed.

## Provisioning and administrative access

Provisioning and privileged administration are separate concerns.

The target release image must not contain user-specific WLAN credentials,
authorized SSH keys, or administrative passwords. Device-specific configuration
is supplied after installation rather than compiled into a per-user image.

The intended long-term Fre3nder provisioning model is:

1. normal network configuration is performed locally through the touchscreen UI;
2. WLAN setup is normal device configuration and does not imply privileged
   administrative access;
3. root/SSH administration is disabled until explicitly enabled by the user;
4. enabling root/SSH requires a clear warning and explicit local confirmation;
5. SSH administration uses public-key authentication rather than remote password
   authentication; and
6. authorized public keys are imported separately from the SSH enable/disable
   state.

A FAT32 USB provisioning medium is an acceptable headless and development path.
It may provide files such as `wpa_supplicant.conf` and `authorized_keys` without
embedding those private inputs in the built image. This path is also intended to
remain useful for development, recovery, and headless administration after a
touchscreen provisioning UI exists.

USB provisioning remains boot-local and copies credentials into volatile
storage under `/run`; it does not silently claim Raspberry-Pi-style first-boot
persistence. When the persistent root is active, Dropbear stores only its host
identity under `/home/fre3nder/.fre3nder/ssh`. The SSH enable marker and imported
authorized keys remain separate boot-local inputs until a later product
configuration flow deliberately owns them.

The touchscreen provisioning UI is a later product-level target and is not a
requirement for final `2026.1`; the headless administrative network path remains
the qualified requirement for that release.

## Required design boundaries

The open image must not, without an explicit separately authorized need:

- alter eFuses, RPMB, boot0/boot1, eMMC hardware boot configuration, factory
  identity data, MAC/serial information, or BootROM recovery access;
- consume stock loader/A-B structures merely because they appear unused;
- depend on a non-documented permanent special boot state; or
- infer a complete Stock return or factory-identity preservation from bounded
  recovery and selector checks.

See [storage layout](storage-layout.md) for protected storage and
[recovery](recovery.md) for supported recovery operations and their limits.
