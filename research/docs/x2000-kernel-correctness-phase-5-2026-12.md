# Fre3nder X2000 kernel correctness corrections, Phase 5

## Executive summary

Phase 5 addressed the 15 demonstrated defects in the [Phase 4 audit](x2000-kernel-correctness-final-audit-2026-12.md#newly-demonstrated-implementation-defects).
Six corrections are **CORRECTED AND VERIFIED** by static evidence. Eight
are **CORRECTED WITH QUALIFICATION LIMITATIONS**. DMMU construction is
**PARTIALLY CORRECTED** because a compound composer submission still cannot
safely unwind independently accepted mappings. All 15 findings have a
separate functional commit, bringing the December series to 73 functional
correction commits. The three broader Phase 4 deferrals remain open.

The ordered five-patch series produces kernel tree
`f138df225839f2ea0f90ef2106a3ac184cf6c9f4`. Replay of every Phase 5
manifest and syntax checks for the effective KE configuration passed.
The reference printer's latest observed runtime remains the operator's
Phase 3 qualification. [Phase 3 qualification](x2000-kernel-correctness-phase-3-qualification-2026-12.md)

## Baseline and scope

| Item | Verified value |
| --- | --- |
| Starting branch and worktree | `main`, clean |
| Fre3nder and Linux releases | `2026.7.a`, `7.3.7-fre3nder` |
| Phase 3 implementation record | `7018679dae8a102615a5a3dd605774b9f65dec5f` |
| Phase 3 qualification report | `ef54aaa02acb` |
| Starting HEAD and Phase 4 audit | `473784bc94b1a97983bd624a40854c8e027b1d9f` |
| Pinned upstream Linux commit | `c75c928bb4af01748aa107d9fb254e7ac79c49a9` |
| Upstream kernel tree | `783e441c1ae43b0e8d533aa5e287820fc20416ef` |
| Phase 4 applied kernel tree | `9a50f87b09fd1f0f12e4f1a84b4608c123f06763` |
| Effective KE configuration SHA-256 | `de74a3a4759b1233af14601c7a1da3454944057f3bd030fdb455b791cd5a0d11` |
| Annotated release tag `2026.6` and target, checked before and after | `69e697cc17aa320172b8ec9ee342d3d42b7ab913` → `0775966a400b44f1c054d930d0fb67a89b33d535` |

Phase 5 changes the platform and board patch layers and the corresponding
[manifest pins](../../configs/x2000/sources.json). The three intervening
patch files, all previous reports, the KE hardware configuration, the
release, the productive build checkout and existing artifacts were used
as read-only inputs. The validation scope covered the 15 audited defects,
their direct dependencies and affected prior fixes. The existing
[Ingenic and NebulaOS provenance](../../docs/licensing-and-provenance.md#buildroot-and-x2000-kernel-provenance)
applies. The small virt-dma change is against the pinned GPL-2.0-only
upstream source.

## Findings and implementation contracts

| Phase 4 finding | Phase 5 commit | Phase 4 status category |
| --- | --- | --- |
| 1 · I²C same-direction repeated START | `65f7725` | CORRECTED WITH QUALIFICATION LIMITATIONS |
| 2 · I²C abort codes | `046f037` | CORRECTED AND VERIFIED |
| 3 · I²C initialization and resume | `4956b38` | CORRECTED AND VERIFIED |
| 4 · PDMA IRQ ownership | `678ee3a` | CORRECTED WITH QUALIFICATION LIMITATIONS |
| 5 · PDMA terminal errors | `df7406a` | CORRECTED WITH QUALIFICATION LIMITATIONS |
| 6 · Live MSC teardown | `16158b9` | CORRECTED WITH QUALIFICATION LIMITATIONS |
| 7 · DPU register access in standby | `66a8825` | CORRECTED WITH QUALIFICATION LIMITATIONS |
| 8 · DPU sysfs context lifetime | `d1d3642` | CORRECTED AND VERIFIED |
| 9 · Optional composer layer export | `1f0a217` | CORRECTED WITH QUALIFICATION LIMITATIONS |
| 10 · RDMA vsync ioctl | `0c367d8` | CORRECTED AND VERIFIED |
| 11 · Framebuffer mmap range | `4bb0479` | CORRECTED AND VERIFIED |
| 12 · RTC alarm race | `8e79ffa` | CORRECTED AND VERIFIED |
| 13 · PWM DMA debug failures | `92fbcfa` | CORRECTED WITH QUALIFICATION LIMITATIONS |
| 14 · DMMU mapping construction | `e9ebe86` | PARTIALLY CORRECTED |
| 15 · Binary RGB565 conversion | `942bcce` | CORRECTED WITH QUALIFICATION LIMITATIONS |

### I²C and MSC

1. **Repeated START.** The baseline generated identical FIFO commands for
   same-direction message boundaries with and without START. Ingenic
   documents `I2C_DC` bit 10 as requesting START before that byte when
   controller restart is enabled. Both FIFO writers now consume it once,
   on the first command of a same-direction restarted message. Only the
   vector's last command requests STOP. Direction changes retain the
   original hardware-generated restart used by the NS2009 write-to-read
   path. Valid same-address `I2C_M_NOSTART` continuations keep the bit
   clear. Invalid continuations, unsupported flags and vectors requiring
   restart in non-restart builds fail before transfer. Wire-level
   qualification of the newly explicit restart remains open.
   [Ingenic master transfer guide](https://forum.ingenic.com/official-docs/id-387.html?model=49&ver=v1.0)
   [Linux I²C protocol](https://docs.kernel.org/i2c/i2c-protocol.html)

2. **Abort handling.** The failing baseline decoded aborts differently in
   each direction and retried a data NACK. The shared decoder checks raw
   status, reads the source before clearing it and keeps a late abort
   latched across message boundaries. Address and general-call address
   NACK return `-ENXIO`. Data NACK returns `-EREMOTEIO`. An invalid
   general-call read returns `-EINVAL`. Other or unspecified aborts
   return `-EIO`. Arbitration loss alone returns `-EAGAIN`. Mixed bits
   that indicate another abort cause keep its nonretry result. The pinned
   I²C core retries `-EAGAIN` and a failed controller reset returns its
   own error. [Ingenic I²C registers](https://forum.ingenic.com/official-docs/id-385.html)
   [Linux I²C fault codes](https://docs.kernel.org/i2c/fault-codes.html)

3. **Initialization, reset and resume.** Probe previously ignored speed
   setup failure and resume ignored reset failure. The timing setup rejects
   invalid divisors and returns failed disable before programming registers.
   Probe requires successful setup, enable and IRQ acquisition before
   adapter registration. Resume propagates temporary clock acquisition and
   reset errors. A failed reset keeps `needs_reset` set and the next
   transfer retries full timing and enable setup before queuing data.
   Disable and interrupt masking still drain the handler before a failed
   transfer ends its buffer lifetime or reuses its completion.

6. **Live MSC teardown.** The baseline passed `dead=1` for both teardown
   sites. The driver now uses the pinned `sdhci_pltfm_remove()` all-ones
   interrupt-status check while MMIO and clocks are held. An accessible
   host takes the core's normal MMC removal path. The MMC core stops
   detection and removes the card driver, then claims and powers off the
   host. SDHCI requests RESET_ALL and polls for completion before dropping
   IRQ, timer, workqueue and ADMA resources. The late WLAN failure first
   removes the rescan-list entry and follows the same host teardown.
   SDHCI's hardware reset timeout remains a void, logged error in the
   pinned core. Live teardown and reset completion require target evidence.
   [Pinned SDHCI core](https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/tree/drivers/mmc/host/sdhci.c?id=c75c928bb4af01748aa107d9fb254e7ac79c49a9)

### Display

7. **Standby.** The baseline left live framebuffer, composer and sysfs
   register operations outside the power mutex. Panning, mode setting,
   composer setup and start, register dumps, and the RDMA release check
   now keep active-state checks and dependent register accesses in the same
   power-lock interval. Active-only requests return `-EBUSY` in standby.
   Stop of an already gated controller returns without MMIO. The DMMU
   callback withdraws saved translations even while blank and avoids
   starting the gated engine. Composer mapping and notifier registration
   run outside the power mutex because DMMU release can reach the driver
   with the handle mutex held. The controller masks and drains its Linux
   IRQ before clock gating, then enables it after both clocks and register
   setup on resume. The DSI recovery worker keeps an active-only transition
   in one power-lock interval. The RGB KE blank and unblank paths still
   use the existing framebuffer and panel integration. The alternate DSI
   host has its own clock and IRQ, which require separate qualification.
   [Fre3nder display operation](../../docs/display.md)

8. **Sysfs lifetime.** The baseline withdrew driver data before removing
   its attributes and the optional DSI group could appear during probe
   before context publication. All device attributes now publish after
   the final context is available. The remove path drains their kernfs
   callbacks before clearing driver data or destroying controller and
   composer state. Prepublication probe failures have no group to drain.
   A nonfatal partial sysfs initialization keeps context valid for every
   successfully published file. The composer master initializes its lock
   before publication and withdraws its global pointer during release.
   [Pinned kernfs removal](https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/tree/fs/kernfs/dir.c?id=c75c928bb4af01748aa107d9fb254e7ac79c49a9)

9. **Composer export.** The old path could register a layer after failed
   DMA allocation, then continue through a failed frame registration.
   Export checks geometry, size, mode, coherent storage, framebuffer
   allocation and composer context before registering any layer. The
   export lock serializes configuration, publication and teardown.
   Registration state tracks the pinned fbdev core's late fbcon failure
   after publication as well as ordinary success. Failure rolls back
   registrations, framebuffer allocations and separately owned DMA
   buffers in reverse order. User opens, mappings and composer submits
   are gated until the batch succeeds. DMA and context state can then be
   retried. The rollback contract covers the unpublished batch. A
   previously active or mapped layer remains subject to the live DPU
   lifetime deferral.
   [Pinned fbdev registration](https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/tree/drivers/video/fbdev/core/fbmem.c?id=c75c928bb4af01748aa107d9fb254e7ac79c49a9)

10. **Vsync ioctl.** The baseline failed to move the consumer position and
    its disabled skip initialization left the effective producer waking
    readers without storing timestamps. The existing 16-slot FIFO now
    stores real `u64` monotonic nanosecond timestamps. A spinlock protects
    both indices and the 64-bit value on MIPS32. A consumer mutex preserves
    the selected entry while copying it to userspace. A full ring keeps
    its queued entries and drops the incoming timestamp. Successful
    delivery advances the read position. Copy faults leave it queued.
    Interrupted waits retain the kernel errno and expiry returns
    `-ETIMEDOUT`. The KE ioctl still copies a `u64`. The alternate
    status-only build waits for a new event.

11. **New mmap ranges.** The previous byte shift and addition could wrap
    before validation. Both framebuffer providers allocate at page-aligned
    DMA addresses. The corrected range check rounds allocation length in
    `u64`, checks that the physical byte range fits and compares the
    requested page count against the remaining pages before adding PFNs.
    The saved compiler reports 32-bit pointers and `unsigned long` and
    the KE uses 4 KiB pages. The 480 × 272, 32-bpp, three-frame allocation
    exposes 383 rounded pages. A request ending on its last page fits.
    An offset at or beyond the allocation, a request extending past the
    remainder and an unrepresentable physical end are rejected. The
    pinned coherent allocator supplies the rounded backing and the driver
    retains the existing cached or write-accelerated remap flags.
    Retirement invalidates the range for new mmap callers under fbdev's
    mmap mutex. Existing VMA lifetime remains deferred.

### DMA, RTC and PWM

4. **PDMA ownership.** The baseline consumed a controller-wide snapshot
   before channel locking. The two handlers now use that read only to
   select candidate channels. Each rereads and acknowledges the current
   bit under the channel's virt-dma lock. `DIRQP` and `DIC` write zero
   only for the selected channel. Retirement and resubmission clear both
   latches under the same ownership lock. A stopped descriptor stays
   retired until the existing completion and tasklet synchronization
   permit release. This removes the software interleaving where an old
   IRQ sample selected a replacement descriptor. Signals raised by the
   device after a forced stop still require evidence that the hardware
   is idle. [Ingenic PDMA register guide](https://forum.ingenic.com/official-docs/id-429.html)
   [Linux DMAengine termination](https://docs.kernel.org/driver-api/dmaengine/client.html#further-apis)

5. **PDMA result.** Address error (`DCS_AR`) and abnormal halt
   (`DCS_HLT`) previously completed through the success callback.
   Either now takes precedence over `DCS_TT` and completes an active
   descriptor with `DMA_TRANS_ABORTED`. The channel reports
   `DMA_ERROR` for its saved failed cookie even without a residue
   query. It holds queued successors until client termination, and
   retains the latest failed cookie until a new terminal failure or
   that cookie is reused. Residue uses the current address estimate
   with a conservative full-length fallback. The hardware evidence
   does not distinguish an address error's read and write sides.
   A latched pending bit without a terminal status cannot complete a
   descriptor. The descriptor IRQ skips successful period notification
   once an error is visible. Virt-dma snapshots an already selected
   cyclic period's result under lock so its valid callback and the
   terminal result can coexist. Healthy noncyclic and cyclic paths
   retain the existing scheduling. [Ingenic PDMA operation](https://forum.ingenic.com/official-docs/id-432.html)

12. **RTC.** The IRQ worker, alarm read and arm operations and other
    control-register read-modify-write paths use `mutexlock`. Register
    write handshakes remain under the inner `mutex_wr_lock`. The worker
    acknowledges the observed flags before releasing the outer mutex,
    then notifies the RTC core and balances the IRQ disable. Remove
    waits for work without holding either mutex. The software alarm
    snapshot follows the programmed time. The counter enable bit,
    devres ownership and NTP-based system time strategy are preserved.

13. **PWM debug DMA.** Busy detection precedes allocation, and allocation
    precedes modifications to the output and DMA registers. Either
    `-EBUSY` or `-ENOMEM` exits the scoped provider mutex without
    publishing a buffer or changing the old waveform. The successful
    opt-in path owns one coherent fixed-pattern buffer through disable.
    Common mode retains the same clock, period, duty and polarity
    calculations. The beeper continues to use common mode.
    [Ingenic X2000 PWM interface](https://forum.ingenic.com/official-docs/id-695.html?model=72&ver=v1.0)

### DMMU and the logo converter

14. **DMMU construction.** The old constructor asserted on invalid
    ranges and consumed unchecked allocations. Each request now checks
    nonzero range, overflow and complete coverage by one VMA under its
    mmap lock. Page-table walking checks present, representable RAM PFNs
    and rejects unsupported entries. The map record, temporary PTE values
    and every missing table are prepared before changing shared DMMU
    tables or page-reserved state. On failure it releases every private
    allocation and any new unpublished handle and MMU notifier.
    Existing translations are preserved on that path. The explicit
    framebuffer ioctl returns the errno and preserves its positive
    table-address result. Implicit composer preparation propagates
    errors before programming the DPU. When one plane has already
    produced an accepted map and a later plane fails, those earlier
    maps remain in the existing address-space owner. Reclaiming them
    safely would need shared mapping lifetime and invalidation
    rules. Page pins, handle and notifier ownership, and hardware TLB
    retirement for accepted mappings remain deferred.

15. **RGB565.** The existing Phase 4 executable still reproduces
    the mismatch on both the five-pixel RGBA fixture and the pinned
    480 × 272 boot image. The C-output oracle for the five pixels is
    `00 f8 e0 07 1f 00 b9 a2 aa 11`. The unchanged 32-bit BGRA
    result matches between the two modes. A source comparison checked
    both Phase 5 branches against these bytes. They now use one
    RGB565 packer and emit the low byte first, including the last
    pixel of an odd-sized image. The 20-byte little-endian header
    retains width, height, bpp, a zero pointer field and background.
    The 32-bit channel order, output error handling, decode cleanup
    and creation mode `0644` are retained. The existing executable
    confirmed modes `0644` and `0600` under umasks `022` and `077`.
    Running the changed converter still requires the operator's
    manual host-tool build. The productive logo input is byte-identical.
    [Boot logo source and preparation](../../assets/bootlogo/README.md)

## Reassessment of the six partially corrected commits

| Original commit | Updated status | Scope of the restored contract |
| --- | --- | --- |
| `fda320b` | CORRECTED WITH QUALIFICATION LIMITATIONS | Distinct same-direction restart and continuation commands, whole-vector prevalidation, retained NS2009 direction change. |
| `a54932c` | CORRECTED WITH QUALIFICATION LIMITATIONS | Live MMC detach and hardware reset precede release. Reset completion and teardown under actual I/O remain open. |
| `4e55ae2` | CORRECTED WITH QUALIFICATION LIMITATIONS | Sysfs context survives callback drainage and incomplete layer export unwinds. Previously live framebuffer references remain deferred. |
| `a663332` | CORRECTED AND VERIFIED | Probe and resume propagate setup errors and a subsequent transfer must successfully reinitialize before reaching the bus. |
| `d48fe65` | CORRECTED WITH QUALIFICATION LIMITATIONS | Active-only framebuffer and composer MMIO share the power lock with blank, unblank and IRQ drainage. Hardware transitions remain open. |
| `3642ba7` | CORRECTED WITH QUALIFICATION LIMITATIONS | Pending-bit ownership is serialized and retired descriptors still survive callbacks. Forced-stop hardware quiescence remains open. |

## Second review and static results

- Every functional commit passed post-commit replay of all five patches.
  A second project-local object store and index replayed the Phase 4
  baseline and all 15 Phase 5 manifests. It verified the upstream tree,
  every patch digest, each pinned result and whitespace in every effective
  source delta. A separate path and byte comparison confirmed 20 effective
  changes and the intended source delta for each commit. Manifest fields
  outside the affected SHA-256 and result tree remain byte-consistent in
  the reviewed diffs. The display, touchscreen and WLAN patch files and
  the boot logo blob match their Phase 4 object IDs.
- The 58 previously audited corrections remain in history. The effective
  source delta intersects files touched by 21 of them. The second pass
  traced their relevant contracts in the new paths. It retained RTC lock
  initialization and work drain, MSC clock references and WLAN publication,
  I²C completion and buffer lifetimes, PWM common-mode state, display
  descriptor checks and panel detach and reattach, channel-local PDMA
  descriptor allocation and retirement, and converter decode and output
  cleanup. The untouched file comparison covers SMP and SMT, clocks
  and FPU, OST and INTC, UART PIO, L2 DMA, watchdog, platform suspend
  and fastboot, board wiring and eMMC layout.
- MIPS GCC 13.4.0 ran `-fsyntax-only` on 12 changed KE kernel units and
  six directly dependent display units with the saved Kbuild options.
  The same 36 inherited warnings appeared in each source tree, with
  zero new or removed warnings. Host `pic2logo.c` passed syntax without
  warnings. The inactive V4L2 composer had no saved build command.
  A separate syntax comparison used the sibling composer flags and
  found the same seven inherited API errors in both trees. Those
  errors involve `strncpy`, the V4L2 file-handle helpers and removed
  buffer-allocation helpers.
- Git worktree, staged and applied-source whitespace checks passed.
  Pinned Linux `checkpatch.pl` reported zero errors and seven advisory
  warnings. Four concern the allocation idiom, two the retained I²C
  brace style and one the existing newline-free sysfs index format.
- The existing kernel manifest and digest fixture, six shell parser
  checks and the Buildroot static and mocked cache prefix passed.
  The prefix included 20 F005 fixtures and seven identity fixtures.
  All 33 display-manager fixtures passed. The separate display service
  fixture reached a stale Fre3nderScreen release assertion
  (`2026.4.a` expected, `2026.4` pinned) and returned the same output
  and status from an archive of the Phase 4 baseline.
- Phase 5 performed no kernel build, host-tool recompilation, device
  access, deployment or device tests. Syntax and fixture evidence
  applies to source and the recorded toolchain configuration.

## Patch and manifest verification

| Ordered patch | SHA-256 | Tree after applying the layer |
| --- | --- | --- |
| `0001-x2000-platform.patch` | `b5d0d33c85396473f075daebe9c0d48f3b3a9ab1c99631ed2cba5f862c233538` | `fc8065f93d3ab96a8eee6810e6cc77d4df98720d` |
| `0002-x2000-display.patch` | `50e4ff298bea856a91183482ef8ed4d6578c6860e50833986601d9072f9c6516` | `11aed9c76bccdf33148619219bc7c66228763bb5` |
| `0003-x2000-touchscreen.patch` | `c44bb5af6fb0d99f0995962ca1345a4627a6dcf287b91c8d12b8830da702fd33` | `3473dea2f99a031c15a46b4e628db04991d5d1ed` |
| `0004-x2000-wlan.patch` | `3a889e8af4decdaf5a081886a46c119aaa8a11a5a1e30e37d1a04323192d33a9` | `2ad4df4fa7afc7887d4462f5e3b6df57e464ed38` |
| `0005-x2000-board.patch` | `dea0855e5a8bedca5236f26d8ea3d4604dc86917c684bbb3ffe515929bd1abb8` | `f138df225839f2ea0f90ef2106a3ac184cf6c9f4` |

The baseline and functional commits independently reproduce these final-layer pins.

| Finding in commit order | Project commit | Applied kernel tree |
| --- | --- | --- |
| Phase 4 baseline | `473784b` | `9a50f87b09fd1f0f12e4f1a84b4608c123f06763` |
| 1 | `65f7725` | `5b6679f83425e9cea48964ac43bf26741f2b585a` |
| 2 | `046f037` | `f06c5d04d72508129548d68ec1f89930e5fdc0af` |
| 3 | `4956b38` | `0024178ef9c7623604455aff6e1e2d3f29aba715` |
| 6 | `16158b9` | `69a5ae4b8018ab1c7f69180499e3417a678f2ca8` |
| 7 | `66a8825` | `899db17dd8ea12c969a1ab0fdccf112bd2c3ddcd` |
| 8 | `d1d3642` | `5c5971b481d775eac832b730d9bc9c88e7dcaa9b` |
| 11 | `4bb0479` | `e8af12ab072504212aa99a8def402cda61c31695` |
| 4 | `678ee3a` | `fb5c2533a6a480c5100d6e293288bf80e4b9d008` |
| 5 | `df7406a` | `b41a0f3f4b382cb848c75299033a1b7fb4b8d82e` |
| 9 | `1f0a217` | `0899e88c1d42dffbbd5ac35860486ff42648bc7f` |
| 10 | `0c367d8` | `894c7fca4f30f96bdb828792aff75d5b8681f4ec` |
| 12 | `8e79ffa` | `84d10bcb7c565f22d5eea171f364b8e204aaa3d1` |
| 13 | `92fbcfa` | `052c5723c5e260796082e16b442c529355c3da47` |
| 14 | `e9ebe86` | `56320497b2474b7bb963fb5bfb5462796e10366f` |
| 15 | `942bcce` | `f138df225839f2ea0f90ef2106a3ac184cf6c9f4` |

## Deferred and unconfirmed findings

The [Phase 4 deferrals](x2000-kernel-correctness-final-audit-2026-12.md#the-three-deferred-findings)
keep their original scope.

- **DMMU mapping lifetime.** DMA-visible pages still lack a complete shared
  pin, invalidation and release contract. Handle lookup and the notifier
  relationship still need lifetime synchronization. The adjacent
  `dmmu_unmap_all()` path can continue looking at a handle after its
  final map released it. The new private construction rollback avoids
  that path. Compound composer unwind and accepted mapping lifetimes
  remain deferred together.
- **PLL and CGU rate-change timeout rollback.** A complete rollback
  needs verified hardware restoration plus consistent clock core
  state after the provider's timeout. The provider and clock-core
  paths retain the Phase 4 disposition.
- **DPU teardown with open files or mappings.** Published framebuffer
  files and VMAs can outlive unregister. Existing scanout and
  exported buffers still require a coordinated final reference and
  hardware idle guarantee before release. Gating new mmap ranges and
  rolling back an incomplete export address earlier points in the
  resource lifetime. Optional sysfs unexport of previously active
  layers remains within the deferred live teardown problem.

The [OST lock and latch semantics, CPU-hotplug IRQ delivery and SDHCI ADMA reserve](x2000-kernel-correctness-final-audit-2026-12.md#the-three-unconfirmed-findings)
remain **UNCONFIRMED**. Their implementation and evidence did not change.
The directly inspected vendor video-mode sysfs handler still assumes
its metadata allocations succeed. The optional DSI host's independent
IRQ and resume-time clock failure handling and the optional PWM provider's
active-DMA unbind lifecycle remain outside the corrected contracts.

## Manual qualification

The smallest operator-run build for this delta is the development
kernel-only scope.

```sh
scripts/build-x2000 --kernel-only --develop
```

It should produce the kernel image, KE DTB, effective configuration,
manifest and checksums under `kernel-only/`. Verify the manifest's
applied tree and the intended development variant. Use the established
operator-controlled A/B procedure with offline artifact checks, the
currently qualified access path and a known-good fallback.
[Kernel-only artifact contract](../../docs/build.md#partial-builds-and-reuse)

| Area | Remaining operator check |
| --- | --- |
| Reference KE runtime | Confirm boot, access, CPU topology, eMMC HS200, WLAN traffic, touchscreen, display, beeper, system time and Klipper/Moonraker readiness. Check both MCU links and kernel diagnostics through a regular test print and sustained operation. |
| I²C and MSC | Confirm the standard NS2009 transaction and correct recovery on the live I²C buses. Qualify same-direction START and no-START with a benign instrumented bus and confirm MSC drain/reset on a dedicated setup. |
| Display and RTC | Exercise repeated blank and unblank, ordinary framebuffer mapping and pan, Vsync delivery and interrupted wait, plus RTC arm/disarm and counter progress. Qualify panel rebind and optional composer export on an appropriate bench. |
| PDMA and optional modes | Forced-stop quiescence, hardware error residue and idle detection need a supported DMA consumer on an isolated bench. Previous platform suspend, fastboot, private-pool and 4Kn qualification gaps remain open. |
| Host converter | Use the revised source to build a standalone test executable. Compare its C and binary payloads at 16 and 32 bpp for the deterministic pixel values and the pinned boot image. Check the original header layout, modes under common umasks and handled decode and output errors. |

A small operator-run host check can use the existing native compiler
against an independently prepared Phase 5 kernel source tree.

```sh
cc -O2 -std=gnu11 -o "<analysis-dir>/pic2logo" "<prepared-kernel-source>/scripts/pic2logo.c" -lm
```

The five RGBA test pixels used above are `ff0000ff`, `00ff0080`,
`0000ff40`, `a755ce17` and `12345678`. Compare the arrays following
`logo_buf_initdata[] __initdata = {` in the C output with the binary
payload after the 20-byte header.

## Final assessment

Phase 5 closes the targeted source correction work for the active KE
platform drivers and the bounded optional paths. One DMMU qualification
boundary remains an implementation limitation. The final applied tree
is reproducible from the pinned upstream commit and the ordered five
patches. The reference printer's Phase 5 boot, runtime and hardware
error paths require the manual qualification above.
