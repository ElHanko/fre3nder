# X2000 kernel correctness audit phase 1 qualification

## Qualified source and artifacts

Phase 1 closed the five confirmed defects in the [original kernel correctness
audit](x2000-kernel-deep-correctness-audit-2026-12.md). The reference Creality
Ender-3 V3 KE runs Fre3nder `2026.7.a` with Linux `7.3.7-fre3nder` from
Fre3nder commit `91858be78ac6ee6ab4182e515021a31526743e9e`. Its upstream
Linux commit is `c75c928bb4af01748aa107d9fb254e7ac79c49a9`. The ordered
five-patch series produces tree `47e1e29dfd15825083ae18aa2edae3f6ca972b82`.

| Commit | Confirmed defect addressed |
| --- | --- |
| `dc38c91` | RTC used mutexes before initialising them. |
| `ed2e531` | MSC allocated a new clock reference on each rate change. |
| `24936a6` | Clocksource selection controlled the shared OST counter used by `sched_clock`. |
| `2fc0987` | The XBurst2 hardware threads were reported as separate physical cores. |
| `91858be` | The SADC parent did not claim or map the full control register range. |

The operator completed static validation, the kernel-only build, the full
development build and the regular A/B deployment. The existing kernel-only
and full manifests record the same clean project commit, development version,
patch result tree, kernel image, device tree and effective configuration.
All files listed in both bundles' `SHA256SUMS` passed offline verification.
[Build artifact contract](../../docs/build.md#partial-builds-and-reuse)

| Artifact | SHA-256 |
| --- | --- |
| `kernel.uImage` | `16858d3b1549d91916560d3040291f365705147102be3f8a88daa335ee3d752e` |
| `ender3-v3-ke.dtb` | `715109777440d0178715f0abce6bcbd18a4c4bdf954744e4f9311da4c1e0647f` |
| `effective-kernel-config` | `de74a3a4759b1233af14601c7a1da3454944057f3bd030fdb455b791cd5a0d11` |
| `rootfs.squashfs` | `e85925f1f53f6cac2a2272e5e64f1c58bd171d3fd858a53c1b82acf80f1be618` |

## Reference system observations

The following runtime evidence comes from the operator's post-deployment
check of the reference printer.

| Area | Observed result |
| --- | --- |
| SMP topology | Both CPUs were online and each reported `thread_siblings_list` as `0-1`. Linux reported the threads as members of the same physical core. |
| OST and scheduler clock | Both initialised, and `jz_clocksource` was the active clocksource. |
| RTC | The RTC could be read and its counter advanced. The reference board lacks a persistently backed hardware clock and continues to synchronise system time over NTP. |
| eMMC and WLAN | eMMC used HS200. The WLAN driver and SDIO device initialised successfully. The system used Ethernet during this check. |
| SADC | All six AUX channels registered, and the SADC control register ranges were reserved as intended. |
| Kernel and interrupts | The check found no obvious new kernel warnings. The interrupt error counter was zero. |
| Klipper and Moonraker | Both were functional. Klipper reported `ready`. Both MCU links recorded zero invalid bytes and zero retransmitted bytes during the observed interval. |

These observations qualify phase 1 for the exercised reference-system
operation. Long-duration operation, alternate system states, WLAN network
traffic and the unexercised fault paths remain outside that qualification.
The [workload and recovery study](x2000-klipper-load-and-recovery-2026-12.md)
and [floating-point investigation](x2000-fpu-investigation-2026-12.md) retain
their own test conditions and conclusions.
