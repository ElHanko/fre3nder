# Fre3nder X2000 kernel correctness audit phase 3 qualification

## Source and build

The operator completed a full development build of Fre3nder `2026.7.a` with
Linux `7.3.7-fre3nder`. This record covers the resulting artifacts and the
initial observation interval on the reference Creality Ender-3 V3 KE.
[Phase 3 implementation](x2000-kernel-correctness-phase-3-2026-12.md)

| Source identity | Value |
| --- | --- |
| Fre3nder project commit | `7018679dae8a102615a5a3dd605774b9f65dec5f` (clean) |
| Upstream Linux commit | `c75c928bb4af01748aa107d9fb254e7ac79c49a9` |
| Upstream Linux tree | `783e441c1ae43b0e8d533aa5e287820fc20416ef` |
| Applied five-patch tree | `9a50f87b09fd1f0f12e4f1a84b4608c123f06763` |
| Component build-input SHA-256 | `acf4a76401be18fc92182fded0e23cab6f8296dabfdb9fe87c38c7b71f36a547` |
| OTA composition build-input SHA-256 | `f3045bc2e61f972207f7eec5acf4f854f20a66e0114e1b9d867dc42a8342eced` |

| Operator build stage | Result | Elapsed |
| --- | --- | --- |
| Preflight | PASS | |
| Kernel | PASS | `00:04:08` |
| Toolchain | PASS | `00:01:53` |
| F005 | PASS | `00:00:06` |
| RootFS | PASS | `00:02:03` |
| OTA | PASS | |
| Full build | PASS | `00:08:10` |

| Verified artifact | Bytes | SHA-256 |
| --- | ---: | --- |
| `kernel.uImage` (including header) | 5,959,744 | `8f92c608767d56da22bac140cfaf8b80d24c729147e1aa55fc2c7c4e273a5dd9` |
| `rootfs.squashfs` | 66,588,672 | `d2589896f0549e60d9628acf71fcdcad534f58e29416b97a664400de79ba006e` |
| `fre3nder-2026.7.a-ender3-v3-ke.ota` | 72,581,120 | `8851411a058d03aeaa7c7a972307bb0e1cc20769c4d732f766baa3b7540a49d9` |
| `ender3-v3-ke.dtb` | | `715109777440d0178715f0abce6bcbd18a4c4bdf954744e4f9311da4c1e0647f` |
| `effective-kernel-config` | | `de74a3a4759b1233af14601c7a1da3454944057f3bd030fdb455b791cd5a0d11` |

The offline check passed every entry in the existing `full`, `kernel-only`
and `rootfs-only` `SHA256SUMS` lists. Their manifest hashes match the files
and their kernel records match the repository manifest, including patch order,
digests and result tree. The component digest was reproduced from the selected
tracked-input snapshot with umask `002`. The composition digest was reproduced
from the checkout. The digest includes filesystem modes, and the two manifests
record different input views at the same commit.
[Source manifest](../../configs/x2000/sources.json)
[Build input hash implementation](../../scripts/x2000-build-input-sha256)

The offline check also verified the OTA member checksums and manifest, the
Ed25519 signature against the public key extracted from the matching RootFS,
and the legacy uImage header and payload CRCs. The signed OTA payload hashes,
sizes and provenance agree with the standalone artifacts and their manifests.
The signature check establishes consistency with the trust anchor shipped in
this RootFS. These checks used the existing artifacts.
[Build artifact contract](../../docs/build.md#inspect-the-artifacts)

## Deployment and initial runtime

The operator reported PASS for all stages of the regular A/B deployment.

| Stage | Result |
| --- | --- |
| Local Artifact Gate | PASS |
| Kernel readback | PASS |
| RootFS readback | PASS |
| Previously active slot preserved | PASS |
| System Persistence Reset | PASS |
| Activation | PASS |
| Reboot | PASS |
| Host Runtime | PASS |
| `DEPLOY_X2000` | PASS |

Slot A booted with `/dev/mmcblk0p7` as the active RootFS. The operator
reported that slot B still contains the Phase 2 installation.
[Phase 2 qualification](x2000-kernel-correctness-phase-2-qualification-2026-12.md)

| Area | Operator observation on the reference printer |
| --- | --- |
| Kernel and topology | Linux `7.3.7-fre3nder` booted. Both logical CPUs were online and reported as SMT siblings of the same physical core. |
| Interrupts and timekeeping | Both CPUs handled interrupts and the interrupt error counter was zero. `jz_clocksource` was active. `sched_clock` reported 24 MHz. The RTC counter and system time worked. |
| Boot and storage | The complete kernel command line was present and correct. Linux detected all ten eMMC partitions. eMMC reported 512-byte logical sectors and HS200. The persistent system and home filesystems were mounted. |
| PDMA, watchdog and suspend | All 32 PDMA channels registered. Watchdog probe succeeded, `/dev/watchdog` and `/dev/watchdog0` existed, and the watchdog appeared in sysfs. The kernel exposed `freeze`, `standby` and `mem`. |
| Display and input | The framebuffer, display controller and both I²C controllers initialized. The touchscreen and PWM beeper registered as input devices. |
| WLAN and USB | The WLAN SDIO device and BCM43430 firmware initialized. Linux detected the USB camera, USB hubs and ASIX Ethernet adapter. |
| SADC | The SADC parent interrupt and all six AUX interrupts were present. |
| Services and diagnostics | Moonraker was active and Klipper reported `ready`. The operator saw no obvious new kernel warnings. |
| Memory | 123 MiB were available out of 242 MiB. The observed memory use was effectively unchanged from Phase 2 at this single sample. |

Deployment and runtime observations in this section and the following section
were supplied by the operator. Independent verification was offline.

## MCU communication and clock synchronization

| Metric | Initial sample at about 108 s | Moonraker sample at `eventtime=340.266580162` |
| --- | ---: | ---: |
| F005 frequency estimate | 119,999,887 Hz | 119,999,948 Hz |
| Host MCU frequency estimate | 49,897,752 Hz | 49,979,168 Hz |
| Host MCU `adj` | 49,919,042 Hz | 49,988,715 Hz |

At the second sample, F005 `bytes_retransmit` was 14, unchanged from the
initial sample. F005 `bytes_invalid` was zero. The host MCU reported zero
retransmitted and zero invalid bytes. Send and receive sequences matched on
both links and no transmit data was queued. The operator observed no link
interruptions or clock synchronization warnings in the inspected log excerpt.

The host estimate moved toward the nominal 50 MHz. The available interval
establishes that trend. Full convergence is still undocumented. The values
are Klipper synchronization estimates and adjustments. They do not measure
a change in the hardware oscillator directly.

## Qualification remaining

The practical Phase 3 hardware qualification is incomplete. A regular test
print and long-term stability remain open. The watchdog was registered without
an expiry test. The advertised sleep states were enumerated without a full
suspend/resume cycle or a fastboot resume. PDMA registration did not exercise
targeted concurrent transfers or fault paths. Private coherent DMA-pool
boundary cases and live panel unbind/rebind were outside the observations.
The reference eMMC establishes continued operation on the existing 512-byte
path. Practical GPT fallback qualification on 4Kn media remains open.
