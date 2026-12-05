# Storage layout

This is the current Fre3nder storage contract for the investigated X2000
reference system. Verify physical layout before using another hardware/firmware
revision. Historical Stock captures do not assign ownership to Fre3nder.

## Fre3nder persistence roles

Fre3nder persistence consists of two separately provisioned ext4 filesystems:

| Logical role | Current backend | Runtime role |
| --- | --- | --- |
| System persistence | `FRE3NDERSYS-U` (USB), `FRE3NDERSYS-I` (eMMC) | OverlayFS `upper` and `work` for `/`, plus explicitly defined boot-control metadata |
| Userdata persistence | `FRE3NDERHOME-U` (USB), `FRE3NDERHOME-I` (eMMC) | mounted at `/home` |

The immutable SquashFS remains the OverlayFS lower and is visible at `/rom`
after the early root switch. `/run` and `/tmp` are tmpfs. The normal data
payload of SYS consists of `upper` and `work`. Additional boot-control
metadata includes the optional legacy `.fre3nder-reset` marker whose exact
`RESET_ON_NEXT_BOOT` content authorizes recreation of those two directories
after the filesystem has been uniquely identified and mounted successfully.
The targeted `.fre3nder-reset-target` marker is consumed only by its intended
A/B root. OTA also stores activation and known-good records alongside `upper`
and `work`; their lifecycle is described in
[OTA](ota.md#persistent-activation-handoff).
Backend discovery uses exact labels and ext4. After the
[eMMC migration](installation.md#migrate-usb-persistence-to-emmc), p9
(`FRE3NDERSYS-I`) and p10 (`FRE3NDERHOME-I`) take precedence as a pair.
USB persistence requires the `-U` labels. For older sticks, see
[relabel an existing USB stick](first-install-storage.md#relabel-an-existing-usb-stick).
The FAT partition supplies [initial provisioning](networking.md#usb-provisioning).
Once provisioning is saved on HOME, the eMMC pair can boot without the stick.

## System timezone on HOME

`/home/.fre3nder/system/timezone` holds the Root-managed IANA timezone selection
as one newline-terminated identifier. Management writes it atomically; new
directories are `0700` and the file is `0600`. It survives OTA and a SYS overlay
reset. `S45fre3nder-time` validates and activates it at boot, defaulting to
`Etc/UTC` for missing, invalid or unsafe configuration. `/etc/localtime` and
`/etc/timezone` are derived overlay state, not the persistence source; a
boot-local `/run/fre3nder/time/timezone` marker prevents early activation on
service restart. See [Management API](api/management.md#get-fre3nderapiv1systemtimezone).

## App runtimes and reserved temporary HOME storage

Package-Core owns two fixed runtime roles. New installations use SYS at
`/opt/fre3nder/apps-v2/<app>/` unless HOME is explicitly selected at
`/home/.fre3nder-runtime/apps-v2/<app>/`. Local installation metadata records
`storage`; missing fields mean `sys`. Updates preserve the role and do not
migrate apps. Both roles use `/home/.fre3nder/packages/<app>/` as the signed
cache and `/home/fre3nder/.local/share/<app>/` as app-owned data. After SYS
reset, S58 reconstructs SYS apps but retains valid, verified HOME runtime files;
required `service restore` actions still run. See [apps](apps.md).

The existing early `fre3nder-root` bootstrap reserves `/home/.tmp/` and clears
its contents at every regular boot, after mounting HOME and before root switch
and rcS. It requires exactly one matching writable ext4 HOME mount, safe real
path components and Root-controlled directories. Missing, wrong or read-only
HOME and nested mounts inside the temporary area prevent cleanup. Deletion is
scoped through directory descriptors and does not follow symlinks outside the
reserved area. A symlink in place of `.tmp` is rejected.

The bootstrap prepares Root-owned `.tmp/` and `.tmp/fre3nder/` with mode `0711`,
and private `uploads/` and `lighttpd/` children initially `0700`. The Maintenance
service grants only its worker group access to `lighttpd/` (`0730`,
`root:fre3nder-management`); management uploads remain Root-only. A Maintenance
restart changes no staged content. A printer reboot deliberately discards
uninstalled uploads. The separate port-80 listener keeps its existing buffer
and access boundary. Host fixtures cover cleanup and permission contracts. On
the Fre3nder development reference X2000, HOME app installation and persistence
across multiple RootFS upgrades with SYS reset were successfully exercised.

## Regular software shutdown

Use a regular software shutdown before removing power. Deployment and OTA
use `reboot` without `-f`. Init runs the shutdown actions in
[`/etc/inittab`](../configs/x2000/rootfs-overlay/etc/inittab) in order.

```sh
/etc/init.d/rcK
/sbin/swapoff -a
/bin/sync
/bin/mount -o remount,ro /
/bin/mount -o remount,ro /run/fre3nder-root/system
/bin/umount -a -r
```

`rcK` stops Moonraker before Klipper and the host MCU. After syncing, Init
remounts the OverlayFS root and its SYS backing mount read-only. The final
unmount pass includes `/home` and attempts a read-only remount if a filesystem
is busy.

Init continues after a remount failure. When diagnosing an unclean shutdown,
check for mount errors and ext4 journal recovery. A power cut bypasses the
shutdown sequence.

## Current A/B mapping

| Logical slot | Kernel | RootFS |
| --- | --- | --- |
| A | `/dev/mmcblk0p5` (`kernel`, 8 MiB) | `/dev/mmcblk0p7` (`rootfs`, 500 MiB) |
| B | `/dev/mmcblk0p6` (`kernel2`, 8 MiB) | `/dev/mmcblk0p8` (`rootfs2`, 500 MiB) |

The existing p1 selector names `ota:kernel` or `ota:kernel2`. Historical
`STOCK_A`/`DEVELOP_B` names identify byte patterns, not present payload ownership.
Identify the active runtime and validate the inactive partition identities before
an authorized write. [OTA](ota.md) and [installation](installation.md) define
those operations; neither slot is permanently reserved for Stock.

## Protected structures and recovery

Preserve GPT and the pre-p1 loader, p2 factory/identity material, p3/p4 RTOS,
boot0/boot1, eMMC hardware boot configuration and RPMB. They are not generic
free space or public configuration stores. Internal p9/p10 hold Stock writable data until explicitly repurposed by the
eMMC migration.
Gate satisfaction does not authorize partition, selector, bootloader or firmware
writes; follow [AGENTS.md](../AGENTS.md) and [recovery](recovery.md).

The full reference GPT/EXT_CSD, mount graph, bootloader placement, capture
limitations and A/B investigation remain in
[Stock storage evidence](../research/docs/storage-layout.md). A live raw ext4
capture is not a clean filesystem snapshot; preserve the separately verified
recovery set and identity material rather than treating a normal HOME/SYS
backup as a complete Stock return set.
