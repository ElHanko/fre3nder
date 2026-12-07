# Fre3nder X2000 kernel correctness audit phase 3

## Baseline and scope

Phase 3 started at Fre3nder `2026.7.a`, commit
`2eb790344a7e70e53b3ae5567b9ffb4c29dafb65`, with Linux `7.3.7-fre3nder`.
The productive upstream pin is `c75c928bb4af01748aa107d9fb254e7ac79c49a9`
with tree `783e441c1ae43b0e8d533aa5e287820fc20416ef`. The applied Phase 2
kernel tree was `9f0e12c68503d753518d7b49b3fcadf1062cb24b`. Phase 3 ends at
kernel correction commit `3ed63d0` and applied tree
`9a50f87b09fd1f0f12e4f1a84b4608c123f06763`. The manifest still defines five
ordered patches. The platform and board patch digests and the applied tree
pin changed. Release `2026.6` still resolves to
`0775966a400b44f1c054d930d0fb67a89b33d535`.
[Kernel source and patch pins](../../configs/x2000/sources.json)

The 41 preceding correction commits comprise nine earlier December fixes,
five Phase 1 fixes and 27 Phase 2 fixes. The existing Phase 2 bundles passed
checksum verification. The operator reported the reference Ender-3 V3 KE
running Phase 2 in slot B with Phase 1 retained in slot A. The Phase 2
qualification report records the observed runtime results and the open
boot-logo, display standby and wake, WLAN traffic and test-print checks.
[Original audit](x2000-kernel-deep-correctness-audit-2026-12.md),
[December corrections](x2000-kernel-audit-fixes-2026-12.md),
[Phase 1 qualification](x2000-kernel-correctness-phase-1-2026-12.md),
[Phase 2 implementation](x2000-kernel-correctness-phase-2-2026-12.md),
[Phase 2 qualification](x2000-kernel-correctness-phase-2-qualification-2026-12.md)

Phase 3 uses the API contracts of the pinned Linux source and the retained
Ingenic and KE implementations. Register evidence came from vendor material,
board source and existing Phase 2 artifacts. The changes preserve board
configuration, device tree, CPU and scheduler policy, UART PIO, L2 DMA cache
maintenance and the current set of power modes. Source provenance and
license notices follow the existing patch layers. The historical reports
match their committed bytes. [Licensing and provenance](../../docs/licensing-and-provenance.md)

## Phase 3 implementation

### Boot, GPT and private DMA pools

- **MIPS ELF (`44b0510`)**. The baseline delta applied `READ_IMPLIES_EXEC`
  on RI/XI-capable CPUs when `PT_GNU_STACK` was absent or executable. The
  pinned `arch/mips/kernel/elf.c` returns false on that CPU path. Phase 3
  restores the complete upstream file byte for byte. `fs/binfmt_elf.c`
  still applies the existing stack policy and MIPS retains the separate
  executable-stack and read-mapping decisions. This is relevant to ELF
  execution on the reference processor.
- **PROM arguments (`c41f5a4`)**. `prom_init_cmdline()` now counts the space
  before each argument after the first against its remaining byte budget.
  The existing reserved byte terminates the result even when a separator or
  argument consumes the last available byte. Starting with argument 1 and
  the order and truncation of the boot arguments are preserved. Ordinary KE
  boot arguments need less than the full buffer.
- **GPT (`37a497e`)**. `efi_partition()` uses `last_lba()` for the fallback
  end and entry validation, both expressed in logical blocks. It retains
  the existing scale factor when handing a partition to the block layer in
  512-byte sectors. This fixes the fallback on a 4Kn disk and corrects the
  one-past-end boundary on 512-byte media. The reference eMMC uses 512-byte
  logical sectors and the same A/B partition layout.
- **Coherent DMA pool (`5db286d`)**. `kernel/dma/coherent.c` searches the
  full bitmap, rejects an exhausted search and marks exactly the rounded
  number of pages under the pool lock. It derives the alignment mask from
  the allocation order and the offset from the DMA base. The CPU base and
  DMA base must allow the same aligned page offset. Allocation zeroes the
  requested bytes and free uses the matching page count. The availability
  query counts bits under the lock and handles devices without a pool.
  The KE DTB declares no private coherent pool. The mapping mechanism and
  L2 DMA cache code retain the baseline behavior.
  [DMA API alignment and release contract](https://docs.kernel.org/core-api/dma-api-howto.html#using-consistent-dma-mappings)

### Suspend and fastboot

- **RTC RAM resume image (`700332f`)**. The linked vendor array contains
  579 words and occupies 2,316 bytes. The old copy used the 2,816-byte
  destination budget. `load_func_to_rtc_ram()` now copies `sizeof` the
  array after clearing RTC RAM as before. Compile-time checks enforce the
  array and data structure sizes and keep code and data windows disjoint.
  The RTC RAM range remains `0xb0004000` through `0xb0004fff`. Its reserved
  data window starts at `0xb0004c00`, above the initial stack pointer.
  [Ingenic X2000 hardware design manual](https://activity.52solution.com/media/%E5%90%9B%E6%AD%A3X2000%E7%A1%AC%E4%BB%B6%E5%BC%80%E5%8F%91%E6%89%8B%E5%86%8C1.3.pdf#page=7)
- **Fastboot snapshot lifetime (`0912d33`)**. The platform `.begin` path
  allocates one OST, CPM and CCU snapshot in sleepable context when fastboot
  is selected for `PM_SUSPEND_MEM`. Allocation failure aborts before the
  vendor register sequence. `.end` releases the snapshot on success or abort.
  The saved state remains live throughout the IRQ-off entry and resume
  paths. The old unused UART allocation and the no-op wake helper were
  removed from this sequence.
- **Fastboot CCU state (`fedde14`)**. The CCU manual gives `LDIMR<n>` a
  32-byte stride from offset `0x300`. Save and restore now access thread 1 at
  `0xb2200320`. The snapshot omits the read-only DIPR pending state. The
  remaining register order and the embedded resume image are preserved.
  [Ingenic XBurst 2 CPU Core Programming Manual, Table 8-1](https://www.manualslib.com/manual/2646351/Ingenic-Xburst-2-Cpu-Core.html?page=84)
- **INTC suspend clock (`ec7e03c`)**. The architecture hooks preserve the
  vendor mask programming. The platform `.begin` obtains and enables the
  existing `gate_intc` before IRQ disable and fails before the IRQ-off
  controller accesses if the clock is unavailable. The platform `.end`
  releases the clock after the hooks restore IRQ masks. Both ends of the
  clock prepare lifetime execute in sleepable context. The gated external
  INTC bank and the runtime per-CPU interrupt path keep their existing roles.
- **OST Syscore clocks (`1bea94c`)**. The ordinary OST references stay
  prepared. The clocksource suspend and resume callbacks use `clk_disable()`
  and `clk_enable()` in the original order. Both handles use X2000's
  `gate_ost` with the fixed `ext` parent. `sched_clock` switches to its saved
  epoch before timekeeping suspends the clocksource. On resume the hardware
  clock is enabled before the scheduler reader is restored. The pinned
  Syscore list order and the Phase 2 `System.map` initcall order support the
  sequence. Fastboot holds a separate enabled reference for its raw OST
  accesses within that interval. Its clock and allocation error paths unwind
  before register access. Normal clocksource selection still leaves the
  shared counter available to `sched_clock`.
  [CCF locking](https://docs.kernel.org/driver-api/clk.html#locking)

### Watchdog, PDMA and display

- **Watchdog pretimeout (`8d922b2`)**. `IRQ_SWITCH` is zero on the KE build.
  Probe masks and acknowledges the watchdog bit in the shared TCU before
  watchdog publication. The existing optional IRQ path installs its action
  before unmasking and reports unrelated interrupts as `IRQ_NONE`. Remove
  masks the watchdog source. The main TCU handler and the independent
  platform restart path preserve their existing behavior.
  [Earlier watchdog and TCU evidence](x2000-kernel-audit-2026-11.md#upstream-boundaries-and-remaining-vendor-paths)
- **Watchdog timeout (`174504f`)**. The pinned watchdog core supplies
  timeout values in seconds. Start and timeout updates convert the requested
  value using the actual enabled clock rate and the existing divide-by-1024
  prescaler. The rounded count must fit the 16-bit field. Updates preserve
  the hardware enable bit and publish the timeout only after programming.
  Ordinary start still arms the counter. Suspend saves the actual armed
  state and resume restarts only a previously armed counter. Probe uses
  balanced managed clock enables and remove withdraws the class device
  before stopping the counter. The default request stays 15 seconds within
  the supported range and the pretimeout threshold stays at two thirds of
  the full count. The KE has no configured feeder in the audited inputs.
  [Ingenic X2000 data sheet, timers](https://www.lumissil.com/assets/pdf/core/X2000_E_H_DS.pdf#page=9)
- **PDMA channel ownership (`788c076`)**. Descriptor selection is local to
  the channel-locked transfer start. A software-emulated cyclic continuation
  uses that channel's active descriptor and recognizes either DMAengine
  callback form. The reference X2000 selects hardware descriptor interrupts.
- **PDMA partial allocation (`8fe699d`)**. Each hardware descriptor is
  charged to the channel under `hdesc_lock` as soon as allocation succeeds.
  The common free path subtracts precisely the successful count if a later
  allocation fails.
- **PDMA termination (`3642ba7`)**. Active descriptors are detached under
  the channel lock and retired through virt-dma. The descriptor IRQ checks
  the active descriptor under that lock and skips a stopping transfer.
  Terminated descriptors remain reserved through callback synchronization.
  Channel release drains callbacks and queued descriptors before destroying
  the descriptor pool. The existing channel-disable and IRQ-completion
  sequences are retained. The source correction covers software lifetime.
  A stop that is still in progress can return `-EBUSY` as before. The vendor
  documentation describes normal transfer end and halt, but leaves the
  in-flight forced-stop and peripheral-withdrawal cases open for hardware
  qualification. The KE UARTs use PIO throughout.
  [Ingenic PDMA operation guide](https://forum.ingenic.com/official-docs/id-432.html)
- **KE panel rebind (`6d1bfc1`)**. Panel remove clears its matching
  registration under the framebuffer registration mutex before clearing the
  guarded GPIO state. The bound DPU retains the same mode descriptor. If
  that panel is modular, the DPU holds a module reference through its bound
  lifetime and drops it on initialization failure or DPU removal. The same
  panel can rebind and use its existing enable callback if scanout is
  active. A blanked DPU powers the panel at the next normal unblank. Other
  panel registrations and the KE timing, color format and GPIO sequence
  retain their previous behavior. Live framebuffer teardown is tracked
  separately below.
- **Logo converter (`a1668a9`, `3ed63d0`)**. `pic2logo` verifies metadata and
  image decode before emitting output. Binary output checks open, stream
  creation, writes and close. Generated C checks the output stream at flush.
  Both paths release decoded pixels. The binary header, pixel ordering,
  supported depths and original `0644` creation mode are preserved. This
  concerns host-side boot-logo generation. Phase 2 already fixed the
  separate allocation for the runtime display logo.

## Findings requiring more evidence or a broader change

- **DMMU mapping lifetime**. The pinned `get_user_pages()` call has no page
  array. `map_node()` stores PFNs and marks pages reserved. The notifier in
  `libdmmu.c` handles MM destruction but lacks range invalidation. An ordinary
  page mapping can change while the device translation survives. A complete
  correction requires DMA page references for normal pages, an explicit
  contract for `VM_PFNMAP`, and invalidation and quiescence of DPU users
  before references are dropped. `dmmu_map()` already combines the mapping
  lock with `mmap_write_lock()`. Notifier callbacks need a compatible lock
  order and non-blockable handling. Pinning pages alone would leave the
  device and MMU contracts incomplete. Explicit composer/DMMU mapping use is
  the relevant runtime condition.
  [Linux DMA page pinning](https://docs.kernel.org/core-api/pin_user_pages.html)
- **PLL and CGU rate-change timeouts**. The v1 PLL provider writes its new
  tuple and ignores the result of `wait_pll_stable()`. The CGU divider's
  `.set_rate()` discards the busy-wait result after changing the divider.
  In the pinned `drivers/clk/clk.c`, `clk_change_rate()` can switch parents
  and issue notifications, ignores `.set_rate()` and `.set_rate_and_parent()`
  results, then recalculates rates and continues the tree. A complete fix
  needs a CCF transaction contract and evidence for restoring a consumer-safe
  hardware state when LOCK or BUSY fails. A saved register value by itself
  establishes neither restored output nor consistent child clocks. Phase 2
  covers registration allocation failure and the earlier CGU `.enable`
  path propagates its timeout.
- **DPU removal with live framebuffers**. Pinned fbdev retains `fb_info`
  references for open files and VMAs retain their files. Unregister withdraws
  the device and drops the registration reference. Operations already in the
  driver and existing vendor physical DMA mappings can outlive that step. The RDMA and composer framebuffer paths release video DMA
  buffers while old owners can still exist. The composer also shares DPU
  state with other paths. A complete fix needs a common shutdown barrier for
  both framebuffer paths and composer consumers, an idle guarantee before
  returning DMA buffers, and device and DMA allocation ownership through
  each last file or mapping reference. The vendor quick-stop helpers discard
  an idle-wait failure. The available hardware evidence gives no verified
  recovery when the engine stays active. Delaying only `framebuffer_release()`
  would leave the DMA and IO lifetimes unresolved.
  [Ingenic Halley5 display developer manual](https://activity.52solution.com/media/02-Halley5_Linux4.4%E5%86%85%E6%A0%B8%E5%BC%80%E5%8F%91%E6%89%8B%E5%86%8C.pdf#page=47)
- **Fastboot state beyond the original software faults**. The public CCU
  manual and retained vendor source describe different addresses for some
  spin-lock and atomic registers. Their use on the KE silicon cut and the
  required DDR and PHY state across resume remain unverified. Phase 3 fixes
  the linked kernel's bounded image, snapshot lifetime and documented CCU
  accesses. The separately built suspend firmware uses its own copies and
  headers and retains its prior evidence and scope.

## Status of all original findings

The line numbers refer to the first line of the finding in the archived
report. Status describes source correctness within the stated conditions.
Hardware observations are recorded separately.
[Original audit and line references](x2000-kernel-deep-correctness-audit-2026-12.md)

| Original confirmed finding | Status | Evidence |
| --- | --- | --- |
| RTC mutex initialization | Corrected | `dc38c91` initializes both locks before use. `b4a2da0` retains that order through RTC publication and teardown. |
| MSC clock references on rate change | Corrected | `ed2e531` uses per-host handles. `a54932c` balances the later probe and removal paths. |
| Global OST used by clocksource and `sched_clock` | Corrected | `24936a6` starts the counter before registering either reader. `1bea94c` preserves the separate suspend reader ordering and the additional fastboot user. |
| XBurst2 thread topology | Corrected | `2fc0987` describes two hardware threads of one core. Phase 2 reported the correct topology on the KE. |
| SADC MMIO range | Corrected | `91858be` maps the full parent window and leaves the six data halfwords to the children. `adec4d5` and `f0c4007` preserve that separation. |

| Original conditional finding | Status | Correction or reason |
| --- | --- | --- |
| 146 · SMP, INTC and OST resource failures | Corrected | `3e51608`, `a724f1f`, `3377c3b` check acquisition and unwind partial initialization before use. |
| 158 · IRQ-off OST and INTC clock APIs | Corrected | `ec7e03c`, `1bea94c` move clock preparation outside the atomic path and preserve the clock lifetimes. |
| 169 · Fastboot resume copy and snapshot lifetime | Corrected | `700332f`, `0912d33`, `fedde14` bound the copy, own the snapshot throughout the transition and fix the documented CCU fields. Full silicon state still requires qualification. |
| 180 · MIPS ELF read-implies-execute | Corrected | `44b0510` restores the exact pinned upstream behavior. |
| 188 · PROM command line | Corrected | `c41f5a4` accounts for separators and termination. |
| 196 · I²C message-vector handling | Corrected | `fda320b` uses current-message lookahead and advertises the implemented transfer contracts. |
| 208 · I²C IRQ after abort | Corrected | `996834b`, `a663332` drain IRQs and pending causes before reuse or teardown. |
| 218 · NS2009 short reads, GPIO status and transforms | Corrected | `3e6f4a9` enforces a complete sample, propagates GPIO errors and applies parsed axis properties. |
| 228 · MSC1 and WLAN publication before registration | Corrected | `a54932c` orders host and WLAN state around successful registration and teardown. |
| 240 · SDHCI zero clock and probe errors | Corrected | `5516d87`, `a54932c` stop the card clock on zero and apply the pinned resource error conventions. |
| 250 · GPT 4Kn fallback | Corrected | `37a497e` checks the logical last LBA and converts to 512-byte units at publication. |
| 260 · Private coherent DMA pools | Corrected | `5db286d` checks boundaries and alignment and pairs allocation, zeroing and release. |
| 269 · DMMU mapping lifetime | Deferred with technical justification | Device invalidation, normal-page and PFN-backed mapping ownership and DPU quiescence need a coordinated design. |
| 279 · PDMA state, ownership and accounting | Corrected | `788c076`, `8fe699d`, `3642ba7` close the proved descriptor selection, accounting and software lifetime faults. Hardware stop behavior remains a qualification item. |
| 290 · Display probe error handling | Corrected | `f007c78`, `4e55ae2`, `11925b4` check allocations, propagate failure and publish after initialization. |
| 301 · Display callback and IRQ lifetime | Partially corrected | `f007c78`, `4e55ae2`, `645c264`, `d48fe65` cover KE callback synchronization, IRQ teardown and clock ownership. `6d1bfc1` covers KE panel rebind. Live DPU framebuffer teardown needs the shutdown and DMA lifetime work above. |
| 311 · RTC clock and queued IRQ work | Corrected | `b4a2da0` balances clock ownership and drains the IRQ and work on removal. |
| 320 · Watchdog timeout and pretimeout | Corrected | `8d922b2`, `174504f` mask the unhandled IRQ source and apply representable, requested counter timeouts. |
| 335 · PWM publication, waveforms and channel arguments | Corrected | `74865e5`, `a7663df`, `443afac` initialize before publication, validate fields and preserve requested polarity. |
| 347 · SADC probe and AUX lifetime | Corrected | `adec4d5`, `f0c4007` balance parent registration and preserve AUX file, IRQ and resource lifetimes. |
| 363 · GPIO IRQ translation and bank setup | Corrected | `24737c2`, `7cda5b1` guard the optional third cell and unwind partial bank setup. |
| 374 · UART mutable shared baud parameters | Corrected | `8edfee8` makes the parameters local to each termios call and preserves PIO. |
| 383 · DWC2 and legacy USB PHY lifetime | Corrected | `079c665`, `8c16002`, `4e36cc1` order gadget work, IRQs, PHY removal and the controller's clock. |
| 396 · PLL registration and rate-change errors | Partially corrected | `68c4cc3` fixes allocation and failure cleanup. PLL and CGU rate rollback remains deferred pending CCF and hardware evidence. |
| 408 · Unchecked logo decode | Corrected | `a1668a9`, `3ed63d0` check decode and output and balance host resources. |
| 416 · OST reader lock and latch | Unconfirmed | Reader and lock are unchanged. Hardware latch and serialization requirements remain open. |
| 424 · INTC migration during CPU hotplug | Unconfirmed | Migration and effective affinity paths are unchanged. Hotplug timing needs hardware evidence. |
| 430 · SDHCI ADMA reserve | Unconfirmed | Table sizing and the 128 MiB transfer split are unchanged. Descriptor headroom remains unqualified. |

| Original verified implementation | Status and recheck |
| --- | --- |
| PLL rate table | Already correct. The five rates and zero sentinel are retained. |
| MSC divider table | Already correct. All 256 encodings and the zero terminator are retained. |
| PLL `clk_init_data` | Already correct. Initialized provider flags and structure are retained. |
| CGU enable timeout | Already correct. Lock release, restored IRQ state and returned timeout are retained. |
| Idle IRQ state | Already correct. The existing `sync` and `wait` sequence is retained. |
| INTC effective affinity | Already correct. The existing per-bank mapping and synchronization are retained. |
| OST CPU map | Already correct. The two KE CPU pairs and bounds are retained. |
| INTC CPU map | Already correct. The two KE CPU pairs and bounds are retained. |
| OST MMIO error convention | Already correct. The Phase 2 error and unwind paths are retained. |
| KE device tree and TFT timing | Already correct. The checked board assignments and RGB565 timing are unchanged. |
| XBurst2 L2 DMA, UART PIO and MSC instance selection | Already correct. Cache maintenance, PIO and CPM selection keep the previously verified behavior. |

The recheck produced no disproven original finding. The original hardware
limitations still include OST latch timing, the cross-thread effects of
individual XBurst2 cache and TLB instructions, DDR and PHY resume state,
and full RTC RAM fastboot resume. Inactive SoCs, panels and PHYs, standalone
suspend firmware, the compressed boot target and the bundled image decoder
have limited reachability or interface evidence. The synthetic FPU results,
previous workload recovery and reports of freezes retain their original
interpretation.
[FPU investigation](x2000-fpu-investigation-2026-12.md),
[Workload and recovery record](x2000-klipper-load-and-recovery-2026-12.md)

## Offline verification

- Each correction matched the full ordered five-patch replay and manifest
  digests. An independent pass replayed Phase 2 and all 17 committed
  correction manifests in a fresh object store and index. It verified the
  baseline, ordered paths, patch digests, applied trees and whitespace in
  the effective kernel deltas. The final applied delta covers 17 paths,
  including four headers. Repository and staged whitespace checks passed.
- MIPS GCC 13.4.0 used the existing development configuration and saved
  compilation flags with output generation replaced by `-fsyntax-only`.
  All 12 changed kernel translation units passed with 23 inherited
  diagnostics and zero new GCC diagnostics. The inherited counts were PROM
  (1), platform PM (7), fastboot (6), coherent DMA (2), OST (3) and INTC
  (4). The host compiler accepted the changed logo converter without
  warnings. The check used headers from the appropriate applied tree. Six
  additional display translation units that use the changed panel headers
  passed with ten inherited diagnostics and zero new GCC diagnostics.
- Linux `checkpatch.pl` reported one indentation error on a changed
  watchdog parameter-description line with inherited vendor indentation
  and ten advisory warnings in the effective kernel diff. The advisories
  covered that indentation, missing SPDX lines in the pre-existing PM
  sources, retained volatile MMIO style, allocator idiom, line lengths and
  the kernel-oriented `sscanf` advisory on the host converter.
- The kernel manifest and digest fixture passed. The static and mocked
  cache portion of `tests/test-x2000-buildroot` passed, with 20 F005 cases
  and seven identity cases. Six X2000 build and fixture scripts passed
  `sh -n`. The later RootFS staging and signing fixtures remain outside
  this verification run.
- The second source pass verified the shared OST counter publication and
  Syscore reader order, the INTC clock bracket, fastboot image dimensions
  and CCU accesses, watchdog field arithmetic, PDMA retirement order and
  KE panel registration. It checked the five Phase 1 invariants and the
  retained DTB inputs, timing, IRQ affinity, UART PIO and L2 DMA paths. The
  DMMU and rate-change provider sources were compared byte for byte to the
  Phase 2 baseline. Phase 3 compilation, linking and device qualification
  remain open.

## Recommended manual qualification

The smallest relevant manual build is
`scripts/build-x2000 --kernel-only --develop`. It should produce the
`kernel.uImage`, KE DTB, effective kernel configuration, manifest and checksums
under `kernel-only/`. Check that the manifest records the Phase 3 applied tree
and kernel identity `7.3.7-fre3nder`. For an operator-authorized deployment,
use the existing A/B artifact, access and recovery checks.
[Kernel-only artifact contract](../../docs/build.md#partial-builds-and-reuse)

| Area | Manual qualification |
| --- | --- |
| Reference KE baseline | Confirm both threads are siblings, timer and interrupt delivery, zero IRQ errors, RTC advancement and system time, eMMC HS200, both I²C controllers, touchscreen, all six SADC channels, USB camera and Ethernet, beeper, and Klipper and Moonraker readiness. Compare both MCU communication counters to the Phase 2 observations. |
| Phase 2 items still open | Check actual boot-logo display, repeated display standby and wake, WLAN data transfer and a normal test print. Observe kernel diagnostics during these checks. |
| Existing platform suspend modes | On suitable hardware and only within the operator's qualification scope, observe IRQ delivery, counter continuity and timekeeping across repeated suspend/resume. Qualify firmware-selected fastboot separately, with evidence for RTC RAM code and DDR/PHY restoration. |
| Storage and DMA | Check the normal 512-byte eMMC path and qualify the 4Kn fallback on separate media. Use an existing supported DMA consumer to exercise ordinary transfer and cancellation. Hardware transfer termination still needs evidence. |
| Display panel | Check KE panel detach and reattach with active and blanked scanout and verify subsequent normal blank and unblank. Live DPU removal is deferred. |
| Watchdog and logo conversion | On an isolated qualification system, check start and repeated timeout updates within the reported range, shared TCU IRQ behavior and armed-state recovery across suspend. Check generated binary and C logos and handled input or output errors in a host qualification run. |

## Ordered replay record

| Fre3nder commit | Applied kernel tree |
| --- | --- |
| `2eb7903` | `9f0e12c68503d753518d7b49b3fcadf1062cb24b` |
| `44b0510` | `6a9f93a045dd390cebb75a6d2244300b9c219c23` |
| `c41f5a4` | `48c43a7130669ff1902fe8eeb3faada7a3112101` |
| `37a497e` | `61bcd905e73ca43bfbef6af9405221e6219d3f1c` |
| `5db286d` | `7d0cda4ad0bf77ff842738f48752eede30688df6` |
| `a1668a9` | `36293af995279c3f8d59dfbf25acb7da596a0d3c` |
| `700332f` | `6faac3fc70d90daee76277887613fbe697533e2c` |
| `0912d33` | `9c764dfc9281b947ce5a1c105a931b657634364e` |
| `fedde14` | `1a3c35e46f15a2b7af89ab3e76e262eb2c28c1e9` |
| `ec7e03c` | `c9d370645ce85a7ce2b41388d3222978a8a357a0` |
| `1bea94c` | `6dfc1a525588417846fd9aae5999971ec0b2e278` |
| `8d922b2` | `30072f45d1b38158043c3d77a618ca3923bff77c` |
| `174504f` | `4060901a29239f875d2907b9edb73597408fb863` |
| `788c076` | `42bdd84646046b87a108119690b384f6c3081cec` |
| `8fe699d` | `f6594e320cff908f893c4fa92a17f8c49ba1e82d` |
| `3642ba7` | `f41ae109c39b373eb9343d3d3a52ec9245d5e2fb` |
| `6d1bfc1` | `cd7aa925fe8a053a74d6b7ce21cf731f2f650ce9` |
| `3ed63d0` | `9a50f87b09fd1f0f12e4f1a84b4608c123f06763` |
