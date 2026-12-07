# Fre3nder X2000 kernel correctness audit phase 2 qualification

## Source and artifacts

The operator completed static validation, the kernel-only build, the full
development build and regular A/B deployment of Phase 2 on the reference
Creality Ender-3 V3 KE. The running development version was Fre3nder
`2026.7.a` with Linux `7.3.7-fre3nder`. Slot B was active and slot A retained
the Phase 1 build. The following evidence describes that reference system and
its observed test interval.
[Phase 2 implementation and static verification](x2000-kernel-correctness-phase-2-2026-12.md)
[Phase 1 qualification](x2000-kernel-correctness-phase-1-2026-12.md)

| Item | Verified value |
| --- | --- |
| Fre3nder project commit | `2eb790344a7e70e53b3ae5567b9ffb4c29dafb65` |
| Pinned upstream Linux commit | `c75c928bb4af01748aa107d9fb254e7ac79c49a9` |
| Applied five-patch kernel tree | `9f0e12c68503d753518d7b49b3fcadf1062cb24b` |
| Kernel image SHA-256 | `1f012fd87e27c04cbd50ce49b42fafb4198d4bcf00c4b63e48bf29be27ee11be` |
| Ender-3 V3 KE DTB SHA-256 | `715109777440d0178715f0abce6bcbd18a4c4bdf954744e4f9311da4c1e0647f` |
| Effective kernel configuration SHA-256 | `de74a3a4759b1233af14601c7a1da3454944057f3bd030fdb455b791cd5a0d11` |
| Full build RootFS SHA-256 | `b1b82d751290e63f1d2ab7ad7aa4f35dccec810c768981e2891d672eb517495f` |

Both existing artifact bundles passed their complete `SHA256SUMS` lists.
Their manifests agree on the clean project commit, development version,
upstream kernel, ordered patch digests, result tree, kernel image, DTB and
effective configuration. Deployment and runtime observations were supplied by
the operator. The artifact verification was performed offline.

## Reference system observations

| Area | Operator observation |
| --- | --- |
| SMP and interrupts | Linux reported the correct SMT topology. Both CPUs handled interrupts. The interrupt error counter was zero. |
| OST and RTC | OST and the clocksource initialized successfully. The RTC counter advanced and system time was correct. |
| eMMC and WLAN | eMMC operated in HS200. The WLAN driver initialized successfully. |
| I²C and touchscreen | Both enabled I²C controllers initialized and the touchscreen worked. |
| Display and beeper | Fre3nderScreen and the beeper worked. |
| USB peripherals | The camera stream and USB Ethernet worked. |
| SADC | All six AUX channels and the SADC parent interrupt registered. |
| Klipper and Moonraker | Both were functional and Klipper reported `ready`. The F005 connection reported zero invalid and zero retransmitted bytes. The host MCU reported 14 retransmitted bytes with no increase at the subsequent sampled points. |
| Kernel diagnostics | The runtime check found no obvious new kernel warnings or functional regressions. |

## Open qualification

Practical checks of the boot logo, display standby and wake, WLAN data
transfer, and a regular test print are still open. The observed operation
establishes partial functional qualification. Long-duration behavior,
alternative modes and unexercised error paths remain open.
