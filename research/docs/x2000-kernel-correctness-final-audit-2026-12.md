# Fre3nder X2000 kernel correctness audit phase 4

## Executive summary

The ordered production patch series reproduces the pinned Linux
`7.3.7-fre3nder` tree. All 329 paths changed by the series match the existing
build source. The build, deployed image identity and initial reference-printer
observations support the Phase 3 baseline. The independent audit verified all
58 correction commits against the applied source. It classified 38 as
**CORRECTED AND VERIFIED**, 14 as **CORRECTED WITH QUALIFICATION LIMITATIONS**,
and six as **PARTIALLY CORRECTED**. The latter two categories account for 20
corrections with outstanding evidence or behavior.

The audit demonstrated 15 additional defects, including 14 with specific
failure conditions and one confirmed by an offline host-tool comparison.
They support a bounded follow-up in the existing drivers. In particular,
framebuffer standby and teardown, I²C transfer
semantics, and live MSC removal have incomplete contracts. The audit also
found concrete faults in explicitly selected DMMU, composer, PDMA, PWM and
host-tool paths. Those paths have a different scope from ordinary KE
printing. Initial boot and enumeration passed on the reference printer.
A regular test print, sustained operation, and the unexercised hardware
transitions are still open. [Phase 3 qualification](x2000-kernel-correctness-phase-3-qualification-2026-12.md)

## Exact source and artifact identity

| Item | Audited value |
| --- | --- |
| Branch and initial worktree | `main`, clean |
| Fre3nder version and audited commit | `2026.7.a`, `7018679dae8a102615a5a3dd605774b9f65dec5f` |
| Linux release | `7.3.7-fre3nder` |
| Upstream kernel commit | `c75c928bb4af01748aa107d9fb254e7ac79c49a9` |
| Upstream kernel tree | `783e441c1ae43b0e8d533aa5e287820fc20416ef` |
| Applied production tree | `9a50f87b09fd1f0f12e4f1a84b4608c123f06763` |
| Annotated `2026.6` tag object | `69e697cc17aa320172b8ec9ee342d3d42b7ab913` |
| `2026.6` tag target | `0775966a400b44f1c054d930d0fb67a89b33d535` |
| Effective KE kernel config SHA-256 | `de74a3a4759b1233af14601c7a1da3454944057f3bd030fdb455b791cd5a0d11` |
| KE DTB SHA-256 | `715109777440d0178715f0abce6bcbd18a4c4bdf954744e4f9311da4c1e0647f` |

The effective configuration is little-endian MIPS with 4 KiB pages, two
logical CPUs, CPU hotplug, `PREEMPT`, platform suspend and noncoherent DMA.
It includes built-in KE framebuffer and panel, the internal DPU composer,
and `CONFIG_MMU_NOTIFIER=y`. The V4L2 composer frontend, PDMA self-test,
I²C character device and USB gadget functions are disabled. The DWC2
dual-role controller and legacy Ingenic PHY are present. The production
UART uses PIO. [Source manifest](../../configs/x2000/sources.json)
[Hardware contract](../../docs/x2000-hardware-contract.md)

## Method and patch verification

The audit used a fresh project-local checkout and index under the ignored
`local/tmp/` area. The existing kernel Git store supplied the pinned
upstream objects. The audit checked the commit and its tree, calculated
SHA-256 from the five tracked patch files, ran `git apply --cached --check`
and `git apply --cached` in order, and recorded each `git write-tree`
result. The materialized files match the independent index. The artifact
comparison checked all net changed files against the existing build source,
the DTB and effective config against the build outputs, and the stored
`xImage` against `kernel.uImage` byte for byte.

| Patch in `patches/kernel/` | Paths in layer | SHA-256 | Applied tree after layer |
| --- | ---: | --- | --- |
| `0001-x2000-platform.patch` | 324 | `9180982ed03ae44a5d1930737d0179a8a774c66196dff6bf2c52010d16b8fffe` | `652332ce58854e760bbd8c80b7d7e6dc58b729a4` |
| `0002-x2000-display.patch` | 3 | `50e4ff298bea856a91183482ef8ed4d6578c6860e50833986601d9072f9c6516` | `68fcd61b716a2378e5e270190df09546f295a793` |
| `0003-x2000-touchscreen.patch` | 3 | `c44bb5af6fb0d99f0995962ca1345a4627a6dcf287b91c8d12b8830da702fd33` | `9cf1d3b21c048c2b2f5354e17837c8020b48d13e` |
| `0004-x2000-wlan.patch` | 3 | `3a889e8af4decdaf5a081886a46c119aaa8a11a5a1e30e37d1a04323192d33a9` | `e067baace414042c0b57d2a8a3f3099283a6d285` |
| `0005-x2000-board.patch` | 39 | `fee1d4cbe676bb61107f0f292990fe748a80e008613cb54bd57ecd06a3c30395` | `9a50f87b09fd1f0f12e4f1a84b4608c123f06763` |

The net series adds 271 files and modifies 58. The audit inventoried the
full delta and used the effective DTB, Kconfig, Kbuild and existing ELF to
establish which paths the KE uses. It examined the vendor drivers together
with the patched MIPS, DMA, MMC, USB, power, timekeeping and fbdev callers.
For each historical correction it replayed the committed manifest in a
separate index, checked its parent-to-result source delta and traced the
current implementation back to the original failure. Resource lifetimes,
locks, return paths and published state were checked against the pinned
core APIs. The eight prior December reports match their bytes at the
audited project commit. The Ingenic and NebulaOS source identities remain
those of the existing manifest and patch headers.
[Licensing and provenance](../../docs/licensing-and-provenance.md#buildroot-and-x2000-kernel-provenance)
[Prior December corrections](x2000-kernel-audit-fixes-2026-12.md)
[Original correctness audit](x2000-kernel-deep-correctness-audit-2026-12.md)

## All 58 correction commits

Each row gives the prior fault and the result of checking its current call
path. **V** means **CORRECTED AND VERIFIED** by the available source or
artifact evidence for that correction. **Q** means **CORRECTED WITH
QUALIFICATION LIMITATIONS** where the source correction is present and an
identified target behavior still needs evidence. **P** means **PARTIALLY
CORRECTED** where part of the original contract remains incomplete in a
reachable path. The classification of each change is narrower than a
claim about its entire driver. Build and runtime qualifications appear
below in their own evidence rows.

### December baseline corrections (9)

| Commit | Status | Prior fault and check in the applied tree |
| --- | :---: | --- |
| `295461e` | V | PLL scan had no terminator. `clk-x2000.c` has a zero sentinel after five entries, and `clk-pll-v1.c` copies the five tuples and uses that count. Phase 2 preserves the table and rejects allocation failure before registration. |
| `2b7d78a` | V | CCF divider search read past the MSC table. The 256 encodings retain divisor `4 × (encoding + 1)` and a separate zeroed terminator. All three MSC divider definitions use that table. |
| `d47a02b` | V | PLL registration passed indeterminate flags. `_ingenic_clk_register_pll()` zero-initializes `clk_init_data` and explicitly assigns descriptor flags and the `ext` parent. |
| `312017f` | V | CGU `.enable` hid a timeout. `clk_cgu_divider_enable()` returns the busy-wait error after restoring the lock and IRQ state. CCF can unwind that enable. Rate changes have a separate unresolved transaction. |
| `964eb6e` | V | WAIT enabled IRQs before generic idle context tracking finished. `ingenic_wait_irqoff()` returns with its incoming IRQ state and `default_idle_call()` enables IRQs after `ct_cpuidle_exit()`. |
| `adce5cf` | V | Linux reported a broader IRQ target than the bank actually programmed. Domain mapping and the two locked affinity writers report the selected bank. Empty online selections fail before MMIO. Pending delivery during hotplug is a separate question. |
| `ed2de15` | V | The OST parser checked capacity after consuming a pair. It now checks before storing the CPU cell of any surplus pair. Both complete KE pairs fit. |
| `4131e9e` | V | The INTC parser had the same boundary mistake. It accepts both complete KE pairs and checks space before writing a surplus pair. |
| `49e17a5` | V | OST mapping failure was tested as NULL. Both calls use `IS_ERR()` and preserve the errno. Failure of the second mapping drops the first window and its reservation. |

### Phase 1 (5)

| Commit | Status | Prior fault and check in the applied tree |
| --- | :---: | --- |
| `dc38c91` | V | RTC used two uninitialized mutexes during probe. Both locks and the work item are ready before the first register write, class registration or IRQ request. `b4a2da0` preserves the order. |
| `ed2e531` | V | MSC allocated a consumer clock handle per rate change. The callback uses the host's three managed mux, `ext` and `mpll` handles throughout their bound lifetime. |
| `24936a6` | Q | A clocksource switch could stop the shared OST counter. The driver starts the counter before both registrations, and clocksource selection no longer stops it. Phase 3 also handles the Syscore reader order. A physical switch and sleep transition remain outside runtime evidence. |
| `2fc0987` | V | Linux showed separate XBurst2 cores. The X2000 primary and secondary report core zero, retain distinct logical CPU IDs, and populate one sibling mask. The reference observation agrees. |
| `91858be` | V | SADC mapped only the first 12 bytes. The parent maps the full DT range and reserves its controls on both sides of the AUX data. The six child halfword claims fit without overlap. |

### Phase 2 (27)

| Commit | Status | Prior fault and check in the applied tree |
| --- | :---: | --- |
| `3e51608` | V | SMP continued after mailbox allocation or IRQ failure. Preparation checks each mapping, trampoline and per-CPU action before mailbox enable. The failure paths release all acquisitions, and an unavailable trampoline prevents secondary boot. |
| `a724f1f` | V | INTC used missing mappings and an invalid parent IRQ. Both maps and the signed IRQ lookup precede publication, followed by checked per-CPU and domain setup. Failure drains unpublished resources before the mandatory controller aborts boot. |
| `3377c3b` | Q | OST continued after setup errors and leaked reservations. Lookup, prepare/enable, per-CPU allocation and IRQ request are ordered before publishing timer state. The original boot-enabled gate fallback still permits a NULL handle if a gate lookup fails. The reference used the normal provider path. |
| `fda320b` | P | I²C indexed a moving message pointer twice and advertised unsupported forms. The lookahead and admission checks now cover zero length, address consistency and flags. Accepted same-direction combined messages still lack an explicit repeated START. |
| `996834b` | V | A timed-out I²C IRQ could still touch the old buffer. Abort drains the IRQ, masks the controller, clears pending causes and completes reset before reuse. A failed reset leaves `needs_reset` set. On the success path the handler stops touching the buffers before completing. |
| `3e6f4a9` | V | Touch accepted short samples and negative GPIO values and ignored coordinate transforms. `ns2009_ts_read_data()` requires two bytes, GPIO errors stop the poll, and `touchscreen_report_pos()` applies the parsed properties. |
| `8edfee8` | V | Two UARTs shared a mutable baud result. Each call computes divisor, UMR and UACR in call-local storage before the port-locked DLAB writes. PIO and post-unlock SysRq dispatch retain the earlier synchronization. |
| `68c4cc3` | V | PLL could register a missing rate table. Allocation failure frees the provider before registration. Failed registration frees both allocations. The three active PLL descriptors always supply the terminated table. |
| `5516d87` | V | A zero MSC card rate changed software state without stopping the clock. The callback now calls `sdhci_set_clock()` first, and zero returns before CPM parent or rate operations. |
| `b4a2da0` | V | RTC double-released a managed handle and could free state under queued work. Remove blocks new work and drains the handler and worker. Devres then removes the IRQ and RTC device and releases MMIO and clock. The alarm register race below is separate from teardown. |
| `079c665` | V | DWC2 leaked its clock and left `dwc2_mode` callable on unbind. The handle is managed and driver device groups remove the attribute before driver state disappears. |
| `8c16002` | V | DWC2 assumed a legacy PHY when reading `external-vbus-detect`. The guard covers the generic and no-legacy-PHY outcomes and preserves the KE legacy path. |
| `74865e5` | V | PWM published before its lock, clocks and IRQ were ready, and lost a probe error. Each precedes `devm_pwmchip_add()` and the managed unwind reverses acquisition. The separately selected PWM DMA mode retains faults. |
| `24737c2` | V | Two-cell GPIO IRQ translation read a third cell. Pin and count are checked before access to pull/filter data. Translation through `gpiod_to_irq()` continues to use the bank's domain. |
| `adec4d5` | V | SADC confused hardware IRQ positions with a contiguous Linux IRQ range. The parent installs the real domain, checks each mapping, demultiplexes by hardware number and removes children before releasing the parent action and domain. |
| `f0c4007` | Q | AUX published an unstable name and mishandled timeout, buffer length and VREF. The misc name and kref outlive deregistration, open-file operations check `present`, and sample and user-access errors propagate. Physical conversion and late IRQ timing were outside the observation. |
| `a54932c` | P | WLAN could see a partly registered or released host. The registered-host list and WLAN state are withdrawn under their locks before devres releases them. Probe errors and the late/reprobe sequence are handled. Live removal still supplies the dead-controller flag to SDHCI. |
| `a7663df` | Q | PWM could overflow the phase fields and overwrite polarity. The common waveform checks both 16-bit phases before MMIO and assigns high and low intervals by requested polarity. The ordinary beeper uses this path. Physical inverted and endpoint duty states remain unmeasured. |
| `443afac` | V | PWM debug treated private data as a PWM chip and accepted invalid indices. The helpers use the registered chip and validate channel selection and free indices. This verifies selection, with separate DMA debug faults below. |
| `7cda5b1` | V | Failure part-way through GPIO setup left earlier banks published. Bank count and allocations are checked. The unwind removes chips and chained handlers, waits for handler readers, and disposes mappings while bank memory is still live. |
| `4e36cc1` | Q | USB PHY work could run after its state disappeared. A device link orders the DWC2 consumer before the legacy supplier. IRQ teardown precedes work drain, and peripheral detach withdraws the gadget before synchronizing IRQ/work. The KE image has no bound gadget function from its shipped config. |
| `f007c78` | Q | DPU depended on unchecked descriptor aliases and freed mappings before IRQs. Checks precede each KSEG1 conversion. The devres group handles late panel-triggered failure, and IRQ/free and DSI work order are corrected. Quick-stop and live-user teardown still limit the lifetime guarantee. |
| `4e55ae2` | P | Primary framebuffer publication preceded initialization. Registration now follows scanout and composer setup and unwinds registration failure. Optional layer export still publishes incomplete state on allocation failure, and final sysfs teardown has the context-order bug below. |
| `645c264` | V | KE callbacks could reach a detached panel GPIO descriptor. The panel mutex protects the pointer through each callback and detachment. Later rebind logic retains that protection. |
| `11925b4` | V | A failed boot-logo copy allocation led to NULL use. Initial copy is guarded, and `pan_init_logo()` skips the optional logo when the copy is unavailable. The active 32-bit conversion is intact. |
| `a663332` | P | I²C IRQ publication preceded completion and controller setup. IRQ installation now follows completion, masking and the enable check. The speed helper still discards a disable error, and resume still discards reset failure. |
| `d48fe65` | P | Blank/unblank unbalanced DPU clock ownership. `power_lock` and `clocks_enabled` serialize the two power paths, with proper rollback if the second enable fails. Other live framebuffer and composer operations can still reach gated registers. |

### Phase 3 (17)

| Commit | Status | Prior fault and check in the applied tree |
| --- | :---: | --- |
| `44b0510` | V | The vendor ELF delta gave RI/XI systems execute permission on ordinary read mappings. `arch/mips/kernel/elf.c` matches the pinned upstream file byte for byte. Stack handling remains in the generic ELF loader. |
| `c41f5a4` | V | PROM counted argument bytes without spaces. Each emitted byte now consumes the same bounded budget, leaving one byte for the final NUL even when a separator consumes the last byte. |
| `37a497e` | Q | GPT fallback used 512-byte sectors as logical LBAs. `efi_partition()` uses `last_lba()` and converts to 512-byte sectors only for partition publication. The 4Kn case is verified by source arithmetic. Hardware evidence covers the KE's 512-byte path. |
| `5db286d` | Q | Private DMA pools could overlap, misalign and return uninitialized buffers. The locked full-bitmap search applies base-relative order alignment and reserves exactly the pages released by the paired free. The allocated bytes are zeroed. No private pool is selected by the KE DTB. |
| `a1668a9` | V | The logo converter dereferenced an unchecked decode and ignored output errors. It checks metadata, decode, open, stream creation, writes and close or flush. It releases pixels on every exit after decode. The separate binary RGB565 conversion defect predates these checks. |
| `700332f` | V | The fastboot resume copy read beyond its source array. It copies 579 words (2,316 bytes) within the 2,816-byte code budget. Compile-time checks keep the code and data windows within RTC RAM and disjoint. |
| `0912d33` | V | Fastboot allocated unchecked snapshots with IRQs off and leaked buffers. One allocation and an OST reference are acquired in the sleepable begin phase and released through the end hook, including abort after subsequent INTC setup failure. |
| `fedde14` | Q | Fastboot saved/restored the wrong second local debug mask and wrote a pending register. `ccu_store()` and `ccu_restore()` use the documented 32-byte `LDIMR` stride and omit read-only `DIPR`. Full KE register and resume behavior remains open. |
| `ec7e03c` | Q | The INTC suspend hooks prepared clocks with IRQs disabled. Sleepable begin/end own `gate_intc` around external INTC mask MMIO. The vendor mask sequence and wake delivery across actual sleep remain hardware checks. |
| `1bea94c` | Q | The OST Syscore callbacks used the sleepable CCF API. They now change enabled references on already prepared gates. The scheduler reader suspends before timekeeping and resumes after its clocks. Fastboot holds a separate reference while reading raw OST state. |
| `8d922b2` | Q | An unhandled watchdog pretimeout could assert the shared TCU IRQ. The active `IRQ_SWITCH=0` path masks and acknowledges the watchdog source before registration and leaves it masked. Ordinary TCU actions remain in their own handler. Hardware expiry remains open. |
| `174504f` | Q | Start armed an unprogrammed watchdog and later updates could ignore the requested timeout. The enabled clock rate and divide-by-1024 yield a checked 16-bit count. Start programs before arming, update preserves armed state and resume restarts only a previously armed counter. Expiry and programmed duration remain unmeasured. |
| `788c076` | V | Descriptor selection shared a static across channel locks. Selection and continuation now use the local descriptor or that channel's `sdesc`. Both callback forms are checked for the software cyclic path. X2000 selects hardware descriptor interrupts. |
| `8fe699d` | V | Partial descriptor allocation subtracted charges that were never made. Charging now follows each successful pool allocation under `hdesc_lock`, so failure returns exactly the acquired descriptors and charges. |
| `3642ba7` | P | Stop could free a descriptor before a callback or IRQ used it. Retired descriptors survive callback synchronization and both IRQ handlers take the channel lock. An IRQ already sampled by the top-level handler can still be attributed to a subsequent transfer. Forced-stop hardware quiescence is also unqualified. |
| `6d1bfc1` | Q | A detached KE panel could not rejoin its still-bound DPU. The matching registration is cleared, module owner is held through the bound lifetime, and rebind honors the DPU power lock. Live reattach in both standby and scanout states remains open. |
| `3ed63d0` | V | The intermediate change lost the original creation permissions. `open()` again requests `0644` subject to the process umask, and the host artifact check produced that mode. |

## Disposition of the original findings

Line numbers identify the archived audit findings. The disposition covers
each original finding as a whole, which can span several corrections.
[Original findings](x2000-kernel-deep-correctness-audit-2026-12.md)

| Original finding | Final status | Basis |
| --- | --- | --- |
| 65 · RTC uninitialized mutexes | CORRECTED AND VERIFIED | `dc38c91`, retained by `b4a2da0`. |
| 80 · MSC clock references | CORRECTED AND VERIFIED | `ed2e531`, retained by `a54932c`. |
| 95 · Global OST lifetime | CORRECTED WITH QUALIFICATION LIMITATIONS | `24936a6`, `1bea94c`. Reader and clock ownership verified in source. |
| 111 · SMT topology | CORRECTED AND VERIFIED | `2fc0987` and observed thread topology. |
| 128 · SADC control resource | CORRECTED AND VERIFIED | `91858be`, `adec4d5`, `f0c4007`. |
| 146 · SMP, INTC and OST resource failures | CORRECTED WITH QUALIFICATION LIMITATIONS | `3e51608`, `a724f1f`, `3377c3b`. OST fallback and physical fault paths are limited. |
| 158 · IRQ-off clock operations | CORRECTED WITH QUALIFICATION LIMITATIONS | `ec7e03c`, `1bea94c`. Actual suspend/resume remains open. |
| 169 · Fastboot copy and snapshot | CORRECTED WITH QUALIFICATION LIMITATIONS | `700332f`, `0912d33`, `fedde14`. Linked kernel bounds and ownership verified. Full resume remains open. |
| 180 · MIPS ELF read-implies-execute | CORRECTED AND VERIFIED | `44b0510` restores the pinned source. |
| 188 · PROM command line | CORRECTED AND VERIFIED | `c41f5a4` accounts for the complete byte budget. |
| 196 · I²C message-vector handling | PARTIALLY CORRECTED | `fda320b` fixes indexing and capability admission. Same-direction repeated START remains incomplete. |
| 208 · I²C IRQ after abort | CORRECTED AND VERIFIED | `996834b` drains the old handler and keeps failed-reset state. `a663332` orders IRQ publication. Separate I²C error reporting and resume paths remain below. |
| 218 · NS2009 sampling and transforms | CORRECTED AND VERIFIED | `3e6f4a9` restores all three software checks. |
| 228 · WLAN host publication and withdrawal | PARTIALLY CORRECTED | `a54932c` fixes the original list and lookup lifetimes. Teardown can still skip the live controller's reset. |
| 240 · SDHCI zero rate and probe errors | CORRECTED AND VERIFIED | `5516d87` and the checked managed acquisitions in `a54932c`. |
| 250 · GPT 4Kn fallback | CORRECTED WITH QUALIFICATION LIMITATIONS | `37a497e` fixes logical LBAs. 4Kn media are outside the hardware evidence. |
| 260 · Private coherent DMA pools | CORRECTED WITH QUALIFICATION LIMITATIONS | `5db286d`. No such pool is present in the KE DTB. |
| 269 · DMMU mapping lifetime | DEFERRED WITH TECHNICAL JUSTIFICATION | Device translation and MM lifetime need a common contract. |
| 279 · PDMA state and descriptor lifetime | PARTIALLY CORRECTED | `788c076` and `8fe699d` restore channel and allocation ownership. `3642ba7` addresses tasklet lifetime. Stale IRQs and force-stop evidence remain. |
| 290 · Display probe resources | PARTIALLY CORRECTED | `f007c78`, `4e55ae2`, `11925b4` fix initial RDMA and composer setup. Optional layer export still mishandles allocations. |
| 301 · Display callbacks and IRQs | PARTIALLY CORRECTED | `f007c78`, `645c264`, `6d1bfc1` close the original panel and DPU IRQ lifetimes. `d48fe65` balances power transitions. Other published callbacks and live framebuffer owners still need coordination. |
| 311 · RTC clock and queued IRQ work | CORRECTED AND VERIFIED | `b4a2da0` withdraws and drains users before dropping the clock. |
| 320 · Watchdog timeout and pretimeout | CORRECTED WITH QUALIFICATION LIMITATIONS | `8d922b2`, `174504f`. Start, update, mask and armed-state handling checked in source. |
| 335 · PWM publication, waveforms and debug channel | CORRECTED WITH QUALIFICATION LIMITATIONS | `74865e5`, `a7663df`, `443afac`. Physical waveform qualification and the independent DMA mode remain open. |
| 347 · SADC IRQ domain and AUX misc I/O | CORRECTED WITH QUALIFICATION LIMITATIONS | `adec4d5`, `f0c4007`. IRQ registration is observed, fault and sample timing qualify separately. |
| 363 · GPIO IRQ cell and probe unwind | CORRECTED AND VERIFIED | `24737c2`, `7cda5b1`. |
| 374 · UART baud result | CORRECTED AND VERIFIED | `8edfee8`. The PIO path retains its earlier per-port lock. |
| 383 · DWC2 and PHY lifetime | CORRECTED WITH QUALIFICATION LIMITATIONS | `079c665`, `8c16002`, `4e36cc1`. Reference USB evidence is host enumeration. |
| 396 · PLL registration and rate-change error handling | PARTIALLY CORRECTED | `68c4cc3` fixes registration. Rate-change rollback is DEFERRED WITH TECHNICAL JUSTIFICATION. |
| 408 · Unchecked logo decode | CORRECTED AND VERIFIED | `a1668a9`, `3ed63d0`. Error and file-mode contracts are preserved. |
| 416 · OST lock and latch | UNCONFIRMED | Ordered reads and call context are known. Hardware latch behavior and fault-context reentry lack the required evidence. |
| 424 · Loss of a pending IRQ on CPU offline | UNCONFIRMED | The software reroutes and publishes the selected bank. Pending-state behavior across that interval remains unresolved. |
| 430 · SDHCI ADMA reserve | UNCONFIRMED | Normal aligned and SDIO paths have a useful bound. General eMMC request reachability at the descriptor limit remains unresolved. |

The nine earlier December corrections were **ALREADY CORRECT** at the time
of the archived audit. The Phase 4 entries verify their continued presence.
The KE DTB assignments and TFT geometry, the retained L2 invalidation
sequence, the UART PIO lock and the MSC instance selection are also
**ALREADY CORRECT** within the source and artifact evidence described below.
Silicon-dependent cache and TLB effects, full DDR/PHY resume, and functions
outside the effective KE build remain **NOT VERIFIABLE WITH AVAILABLE
EVIDENCE**. No original finding was classified **DISPROVEN**.

## Subsystem interactions

### SMP, interrupt routing, timekeeping and suspend

- The SMP failure paths keep the secondary offline before mailbox or
  per-CPU state can be used. The driver's successful secondary path sets up
  the mailbox, INTC bank and OST event before generic MIPS sets it online.
  The new sibling topology also reaches `calculate_cpu_foreign_map()`.
  XBurst2's R4K cache dispatch already bypasses the remote-cache IPI in
  `arch/mips/mm/c-r4k.c`. Generic non-MMID TLB shootdowns in
  `arch/mips/kernel/smp.c` still use their all-relevant-CPU paths. The
  topology change therefore has no demonstrated regression in those
  software paths. Exact cross-thread cache-instruction semantics remain
  outside software proof. [Ingenic X2000 printer application note](https://www.lumissil.com/assets/pdf/support/app%20notes/AN-X2000-05%20Designing%20A%20Printer%20with%20X2000.pdf#page=1)
- The DTB maps CPU0 at offset zero and CPU1 at offset `0x100` for both
  INTC and OST. The INTC descriptor and bank updates are serialized, and
  event delivery uses per-CPU actions. `ingenic_wait_irqoff()` leaves IRQ
  restoration to generic idle. The OST per-CPU event handler releases its
  timer lock before invoking the clockevent callback.
- The global OST starts before timekeeping and scheduler registration.
  Both gate handles have the fixed 24 MHz `ext` parent. `System.map` records
  timekeeping's initcall before the scheduler clock's. `register_syscore()`
  appends to the list, so reverse suspend freezes the scheduler reader
  first, then timekeeping drops the enabled OST references. Resume reverses
  that order. The OST also remains live across ordinary clocksource
  replacement. S2idle skips the architecture IRQ and Syscore sequence.
- For standby and deep sleep, `x2000_pm_begin()` holds the external INTC
  gate across `arch_suspend_disable_irqs()` and the matching restore. The
  CPU0-only, IRQ-off phase follows secondary-CPU removal. Fastboot keeps an
  extra prepared and enabled OST reference when it snapshots raw registers
  between Syscore calls. `platform_resume_end()` runs even when begin
  fails. The bounded RTC RAM copy, snapshot ownership and CCU `LDIMR` pair
  are verifiable. The retained spin/atomic register addresses and saved
  DDR/PHY values still require evidence for this silicon cut. [Ingenic CCU register table](https://www.manualslib.com/manual/2646351/Ingenic-Xburst-2-Cpu-Core.html?page=84)

### DMA, MSC and storage

- The streaming MIPS DMA sync path invalidates the relevant caches for
  `DMA_FROM_DEVICE` and `DMA_BIDIRECTIONAL`. The active L2 Hit invalidation
  branch retains the leading uncached read and trailing ordering from the
  November correction. `DMA_TO_DEVICE` has no CPU-side invalidate after
  transfer. SDHCI streaming maps are separate from its coherent ADMA
  table, PDMA's coherent descriptor pool and DPU's display buffers. The
  private coherent pool bitmap correction has no caller from a KE DT
  memory region. It leaves the ownership rules for streaming DMA intact.
  [November L2 and DMA integration](x2000-kernel-fix-integration-2026-11.md#l2-and-dma-invalidation)
- PDMA keeps its channel lock over descriptor ownership in the normal and
  descriptor IRQ handlers. The pool stays alive while `vchan_synchronize()`
  kills the tasklet and frees retired descriptors. This covers tasklet
  access, subject to the IRQ ownership gap below and the unverified
  forced-stop hardware path. The effective KE buses use SPI GPIO for the
  board ADXL345 and PIO for UART. SDHCI uses its own ADMA, and the observed
  32-channel PDMA registration supplies no transfer evidence.
- MSC0 and MSC1 still select their own CPM registers. Zero requests stop the
  card clock before any CPM changes. Enumeration and nonzero rates retain
  the existing `ext`/`mpll` choices, instance divider, and HS200 phase path.
  Normal WLAN boot holds `REG_ON` low before host registration. The late
  path enables the 32 kHz pin state, drains the original detect work,
  sequences MMC power with `REG_ON`, and schedules rescan. The local
  `mmc_rescan()` change allows the later scan of the non-removable WLAN
  card. The same sequence is run by a new successful probe after late init.
  SDHCI removal and CCF rate failure have their own remaining contracts.
- `last_lba()` converts the disk capacity to the logical block unit and
  subtracts one. The GPT fallback uses that result for both end clamping
  and validation. The parser scales start and inclusive length once for
  the block layer. The inherited vendor fallback can extend to the physical
  last LBA under its existing policy. The 4Kn correction is a unit fix
  within that policy. [November GPT integration and fixture conditions](x2000-kernel-fix-integration-2026-11.md#gpt-partition-size)

### Display, I²C, touch and PWM

- The compiled DTB matches the KE's panel reset on PB16, backlight on
  PC22, beeper on PWM3/PC03, pen-down on PC15, and WLAN `REG_ON` on PD4.
  UART3 is disabled on the pins assigned to I²C4. The primary framebuffer
  starts at 480 × 272 and 32 bpp. The retained RGB565 panel timing uses
  totals of 540 × 332 at 60 Hz. The power and panel locks preserve the
  GPIO lifetime during detachment and serialized reattachment. The
  ordinary DPU suspend sequence masks the controller IRQ before dropping
  its clocks, and DPU removal frees the action before unmapping MMIO.
  Other framebuffer operations require separate exclusion from standby
  and teardown. [KE display qualification](display-qualification.md)
- NS2009 uses a same-address SMBus I²C-block emulation with a write followed
  by a two-byte read. The current I²C guards permit that transfer and the
  touchscreen consumes bytes only after a complete response. An IRQ that
  signals completion no longer uses the message buffer afterwards. The
  abort path waits for the private handler before allowing the caller to
  release the buffer. Adjacent protocol and error gaps remain below.
- The beeper uses the common PWM waveform. The two bounded phase counts
  and polarity reach the programmed channel without affecting another
  channel's register fields. Debug mode selection is separate from the
  beeper. The active boot-logo Kbuild rule uses generated C in 32-bit
  mode. Its checked copy and the host converter error paths are independent
  of the binary 16-bit compatibility issue.

### RTC, SADC, GPIO, USB, watchdog and boot contracts

- RTC uses the managed clock and a running counter with the reference
  system's NTP policy. The RTC IRQ worker and the register-set operation
  share the same control register, which leaves an alarm race below.
  SADC controls and MFD AUX resources are disjoint. A live AUX reader
  serializes against removal, the parent releases child actions before the
  domain, and `get_user()` preserves the VREF error convention. The NS2009
  touch path remains an independent I²C consumer.
- The KE GPIO bank translator reads only supplied IRQ cells, while GPIO
  consumers use their separate descriptor binding. Partial GPIO registration
  removes bank publication, withdraws the chained handler and waits for RCU
  readers before releasing mappings. DWC2 obtains a managed clock and
  checks the optional legacy PHY. The device link and devres order keep
  GPIO IRQ actions, work items, PHY state and DWC2 consumer lifetimes in
  the intended order. USB host enumeration gives no sample of gadget stop.
- Watchdog timeout math rounds upward at the runtime clock rate and bounds
  the counter before touching the enable bit. Its pretimeout and TCU
  share a parent line, and only the watchdog source is masked by its driver.
  The separate platform restart path retains its earlier watchdog setup.
  RTC alarm and watchdog registration give no evidence of a watchdog reset.
- The PLL table and CGU divider are still the active providers. MIPS ELF
  behavior matches the upstream RI/XI rule. `prom_init_cmdline()` preserves
  argument order and the separator budget while reserving the terminator.
  The deployed KE build uses the existing boot-chain arguments. The Phase
  3 observation confirms the ordinary command line and partition layout.

## Newly demonstrated implementation defects

Fifteen findings below have a concrete software failure path. **CONDITIONAL
DEFECT** identifies a specific call, device state or error needed to reach
the failure. The evidence is from source unless a host artifact check is
identified. These are independent findings. The three previously deferred
findings are accounted for separately.

1. **CONDITIONAL DEFECT · I²C same-direction repeated START.** In
   `module_drivers/drivers/i2c/busses/i2c-ingenic.c:819`, the driver accepts
   an ordinary same-address message boundary and distinguishes
   `MSG_END_REPEAT_START` from `MSG_END_CONTINUE`. Its read and write FIFO
   builders at `:373`, `:498` and `:701` emit the same commands for these
   two states. `I2C_DC_REST` has no write site. The controller sees the same
   sequence whether or not a same-direction boundary requests START.
   This cannot implement both Linux combined-transfer forms. An accepted
   same-direction vector may lose its required address phase. The NS2009's
   write-to-read emulation and observed probe use a different direction
   sequence. The adapter is built in, but this audit found no active KE
   client that requires that same-direction boundary.
   [Linux I²C protocol](https://docs.kernel.org/i2c/i2c-protocol.html#combined-transactions)
2. **CONDITIONAL DEFECT · I²C abort codes.** In the same file at `:650`
   and `:736`, a seven-bit address NACK alone falls through to `-EIO`,
   and arbitration loss also falls through to `-EIO`. The write path
   maps data NACK to `-EAGAIN`, which the I²C core uses for arbitration
   retries. The driver's own abort-bit definitions and
   `Documentation/i2c/fault-codes.rst` establish the mismatch. It is
   reachable when an enabled controller reports these abort causes,
   including address failure on a KE bus. It loses failure information
   and can suppress an expected retry or replay the wrong failure.
   [Linux I²C fault codes](https://docs.kernel.org/i2c/fault-codes.html)
3. **CONDITIONAL DEFECT · I²C initialization or resume can mask a failed
   transition.** `i2c_set_speed()` at `:884` continues after a
   controller-disable timeout.
   Probe then treats the clocked controller as initialized if the later
   enable check succeeds. On resume, `i2c_ingenic_resume()` at `:1146`
   returns success after calling `i2c_ingenic_reset()` even when the latter
   reports a timeout and sets `needs_reset`. The two enabled KE controllers
   take this resume path. A failed initialization may be published, or a
   failed reset may be discovered only by a later client transfer. The
   Phase 2 buffer and IRQ lifetime fixes remain effective.
4. **CONDITIONAL DEFECT · PDMA IRQ ownership can cross transfer boundaries.**
   `module_drivers/drivers/dma/ingenic/ingenic_dma.c:1007` and `:1035` sample
   and acknowledge interrupt status before taking the channel lock. A
   channel can stop and retire its descriptor while a handler with that
   sample is still in flight. `ingenic_dma_synchronize()` at `:893` waits
   for stop completion when needed and synchronizes the virt-dma tasklet.
   It has no barrier against an IRQ that already owns a pending sample.
   After a successful stop/synchronize and a later submission, the handler
   selects the new `sdesc` at `:981` or `:1046`. A previous descriptor event
   can produce a callback for the new cyclic transaction, and a previous
   terminal event can clear current channel state and complete the wrong
   transaction. This is a software ownership interleaving. The register
   effects of forcibly stopping an in-flight transfer are a separate
   hardware question. PDMA registration on the KE did not exercise this
   path. [DMAengine termination contract](https://docs.kernel.org/driver-api/dmaengine/client.html#further-apis)
5. **CONDITIONAL DEFECT · PDMA terminal errors reported as success.**
   `pdma_handle_chan_irq()` at `:974` logs `DCS_AR` or `DCS_HLT` and still
   reaches `vchan_cookie_complete()` at `:989` for a running noncyclic
   transfer. The descriptor result is initialized to `DMA_TRANS_NOERROR`
   in `drivers/dma/virt-dma.h:66` and delivered to callback-result consumers
   by `drivers/dma/virt-dma.c:107`. After a terminal address error or halt,
   a consumer can receive completion success for an incomplete copy or
   slave transfer. This applies when an X2000 PDMA client is using the
   registered engine and receives that terminal status.
6. **CONDITIONAL DEFECT · Live MSC teardown takes the dead-controller
   path.** `module_drivers/drivers/mmc/host/sdhci-ingenic.c:667` and `:708`
   pass `dead=1` for the late WLAN failure and normal remove, with the
   device still mapped and clocks held. `drivers/mmc/host/sdhci.c:5198`
   marks the controller dead, may complete outstanding requests in
   software, and skips `sdhci_reset_for_all()`. `sdhci_needs_reset()` also
   excludes the dead flag. The core then frees IRQ and ADMA resources.
   For a live controller with a transfer outstanding, this path withdraws
   software DMA ownership without establishing that the engine is idle.
   Both bound KE MSC instances use the remove callback. Successful boot
   and normal I/O supply no removal evidence.
7. **CONDITIONAL DEFECT · DPU register operations while standby gates the
   clocks.** `dpu_ctrl_suspend()` in
   `module_drivers/drivers/video/fbdev/ingenic/fb_stage/dpu_ctrl.c:2322`
   drops both enabled references and leaves the framebuffer published.
   `ingenicfb_pan_display()` in the same directory at `ingenicfb.c:854`
   reaches `dpu_ctrl_rdma_change()` at `dpu_ctrl.c:1363`, which reads and
   writes DPU registers without `power_lock` or a clock-state check. This
   remains possible after blank has completed, even when fbdev serializes
   successive ioctls. The call can report that it changed the frame
   without a working controller. The exact bus response to access while
   gated is unverified. The pinned Fre3nderScreen source gates its normal
   framebuffer flush while blanked. The kernel callback remains available.
   [Fre3nder display operation](../../docs/display.md)
8. **CONDITIONAL DEFECT · DPU sysfs context withdrawn before access is
   drained.** `ingenicfb_remove()` at `ingenicfb.c:1541` clears driver
   data before `dpu_sysfs_exit()` removes the files. The helpers in
   `module_drivers/drivers/video/fbdev/ingenic/include/ingenicfb.h:118`
   use that data without a NULL check. For example, the enabled composer
   `show_fbidx()` in `fb_stage/sysfs.c:415` dereferences the shared
   composer context. A callback admitted during DPU unbind can dereference
   NULL before sysfs withdrawal drains it. This is a resource-publication
   bug even with no open framebuffer or DMA mapping.
9. **CONDITIONAL DEFECT · Failed optional composer layer export publishes
   incomplete state.** `hw_composer_fb.c:698` continues after a failed
   coherent allocation and can register a framebuffer with no backing
   store. The converse failure, at `:706`, leaves the allocated buffer
   without a corresponding fb entry. `hw_compfb_export2()` at `:791`
   continues across failed layer registration, and the cleanup at `:824`
   treats a held `fb_info` pointer as sufficient evidence of registration.
   The export control is built and available with the KE's `composer-support`.
   A failed export can expose an unusable framebuffer, leak a layer's
   buffer or attempt to unregister a layer before it was published.
10. **CONDITIONAL DEFECT · The RDMA vsync ioctl does not consume events or
    propagate interruption.** `ingenicfb.c:369` tests the read and write
    positions and returns a timestamp from the read position. In the
    effective branch it never advances that position. `:382` treats a
    negative wait result as success if the subsequent copy succeeds.
    The producer at `:574` advances the write position. A client on the
    normal RDMA framebuffer can keep receiving an old timestamp and can
    receive a successful result after an interrupted wait. The evidence
    covers the vendor ioctl contract. Routine Fre3nderScreen use was
    checked separately from this ioctl.
11. **CONDITIONAL DEFECT · Framebuffer mmap does not safely bound the
    byte range.** `ingenicfb_mmap()` at `ingenicfb.c:540` converts the VMA
    page offset to a MIPS32 `unsigned long` byte offset and then adds the
    VMA length before checking the backing length. The generic fbdev path
    at `drivers/video/fbdev/core/fb_chrdev.c:308` passes the VMA through.
    The MM core's page-count validation does not validate the driver's
    byte conversions. Nonrepresentable offsets can truncate or wrap
    instead of being rejected, so a valid request must be checked in a
    representation that proves the mapping stays inside its allocation.
    This is distinct from the lifetime of an already valid mapping.
12. **CONDITIONAL DEFECT · RTC alarm programming races the IRQ worker.**
    `module_drivers/drivers/rtc/rtc-ingenic.c:139` takes a snapshot of
    `RTC_RTCCR` and later writes the modified snapshot. Alarm operations
    at `:336` and `:375` use `mutexlock`, which the worker does not take.
    The low-level write mutex serializes individual writes only. If an
    alarm is armed or disarmed during that interval, the worker can
    reapply the previous enable state. This is reachable through the RTC
    alarm API and a queued interrupt on the KE. An alarm can be disabled
    or left enabled contrary to the last completed request. The teardown
    work-drain correction and counter initialization remain intact.
13. **CONDITIONAL DEFECT · PWM DMA debug failures escape resource
    handling.** The explicitly selected DMA branch in
    `module_drivers/drivers/pwm/pwm-ingenic-v2.c:468` uses its coherent
    allocation before checking success. The DMA enable path at `:501`
    returns success from the busy limit while holding `chip->mutex`.
    The debug attributes are built with the KE provider. Allocation
    failure can fault, and the busy failure can leave subsequent
    operations blocked on the mutex. The beeper uses common mode and
    does not select this branch.
14. **CONDITIONAL DEFECT · DMMU mapping construction fails unsafely.**
    The built framebuffer DMMU dispatcher at `ingenicfb.c:482` calls
    `arch/mips/xburst2/soc-x2000/libdmmu.c:747`. Range validation in
    `dmmu_make_present()` at `:685` uses kernel assertions for invalid
    VMA ranges. `add_node()` at `:534` also consumes both allocations
    without checking failure. An invalid mapping request or memory
    pressure can therefore fault instead of returning an error and
    unwinding. This is a construction error even if the device has yet
    to consume a translation. The ordinary KE framebuffer UI does not
    rely on these mapping ioctls.
15. **CONFIRMED DEFECT · The host converter's binary 16-bit output does
    not encode RGB565.** `scripts/pic2logo.c:67` calculates a 16-bit
    payload length but swizzles and writes a prefix of 32-bit decoded
    pixels. The C-output branch at `:127` actually packs RGB565. The
    existing host executable processed the pinned 480 × 272 image offline.
    The 32-bit C and binary payloads matched. The 16-bit payload sizes
    matched, but the bytes differed. Both binary files were created with
    mode `0644` in the fixture. The KE kernel uses the working 32-bit
    C-output path. Only the explicitly requested 16-bit binary format is
    affected.

## The three deferred findings

### DMMU mapping lifetime

**DEFERRED WITH TECHNICAL JUSTIFICATION.** The original defect remains in
`arch/mips/xburst2/soc-x2000/libdmmu.c:489`, `:635` and `:685`. The
`get_user_pages()` call populates translations but returns no page array.
The device table records a PFN and sets `PageReserved`, with no retained
DMA page reference. The MMU notifier has a release callback and no range
invalidation. An address-space change can therefore leave a device
translation describing a stale page. `ingenicfb.c:164` and `:455` also tie
the MM release callback to the framebuffer's composer context. That
relationship needs to survive or be withdrawn explicitly during DPU
detachment. The compiled MMU notifier option and framebuffer ioctls make
the path reachable when a client explicitly uses the composer/DMMU interface.
Normal RDMA scanout of driver-owned framebuffer memory supplies no observed
failure of this type. [Linux DMA page pinning](https://docs.kernel.org/core-api/pin_user_pages.html)

A complete correction needs a contract for DMA pins and PFN-backed VMAs,
rollback of a partial map, compatible MMU notifier and mapping lock order,
and DPU/TLB quiescence before page or owner references are released.
Returning error codes for invalid ranges and failed allocations is a
bounded follow-up. It cannot alone make an accepted mapping safe. Revisit
the complete lifetime when there is a supported DMMU consumer and evidence
for the DPU stop and invalidation sequence under concurrent MM changes.

### PLL and CGU rate-change timeout rollback

**DEFERRED WITH TECHNICAL JUSTIFICATION.** The v1 PLL provider writes its
new tuple at `module_drivers/drivers/clk/ingenic-v2/clk-pll-v1.c:110` and
loses the result of `wait_pll_stable()`. The CGU divider's `.set_rate()`
at `clk-div.c:98` loses the busy-wait result. CGU rate changes are on
active MSC, PWM and display paths. Changing a PLL itself requires a rate
request for that PLL or a propagating consumer. CPU frequency scaling is
disabled on the KE, and normal MSC selection uses `mpll` as a parent
without setting its rate. A timeout can leave the clock tree reporting a
successful transaction with unestablished hardware output. The available
reference evidence includes successful initialization and no observed
LOCK/BUSY failure for this audit.

`drivers/clk/clk.c:2456` can alter parent relationships and notify consumers
while ignoring `.set_rate()` and `.set_rate_and_parent()` results. A
provider change that just returns errno cannot restore the complete
transaction. Recovery needs the documented hardware sequence for safe
parent and divider restoration, known clock output after the failure and
consistent CCF state for the downstream consumers. That evidence is still
needed. Provider registration and CGU `.enable` error handling are already
covered by their narrower fixes.

### DPU teardown with open files or mappings

**DEFERRED WITH TECHNICAL JUSTIFICATION.** `get_fb_info()` and fbdev open
in `drivers/video/fbdev/core/fbmem.c:40` and `fb_chrdev.c:326` keep an
`fb_info` reference. Unregister removes publication and drops the registration
reference. A VMA can still hold the file. `framebuffer_release()` in
`fb_info.c:67` warns and returns with outstanding references, while the
KE fb ops omit a final `fb_destroy` destructor. The driver frees RDMA DMA
memory at `ingenicfb.c:1570` and composer-layer memory at
`hw_composer_fb.c:830` even though an existing mapping can remain. In the
composer exit sequence, `dpu_sysfs_exit()` also unexports layers before
the DPU exit attempts to stop the controller. Pending operations and
DMA-visible pages therefore have different lifetimes from the device node.
The case is reachable on the bound KE DPU with open or mapped framebuffer
clients. Normal panel-only rebind leaves the DPU bound and exercises a
different lifetime. Phase 3 supplies no observed live DPU teardown result.

Safe teardown requires withdrawal and drainage of both framebuffer paths
and composer users, an idle guarantee before buffers are returned, and a
device and DMA owner that remains valid until each last file or mapping
reference. `dpu_ctrl_rdma_stop()` and `dpu_ctrl_comp_stop()` discard the
quick-stop idle-wait result. The resource and hardware contracts therefore
remain incomplete even if descriptor cleanup or the final `fb_info`
reference is fixed in isolation. A documented, verified stop or reset
path plus a shared teardown ownership rule is the additional evidence
needed. The sysfs context-order bug can be corrected separately.
[Ingenic Halley5 display developer manual](https://activity.52solution.com/media/02-Halley5_Linux4.4%E5%86%85%E6%A0%B8%E5%BC%80%E5%8F%91%E6%89%8B%E5%86%8C.pdf#page=47)

## The three unconfirmed findings

- **UNCONFIRMED · OST locking and latch semantics.** The reader at
  `module_drivers/drivers/clocksource/ingenic_core_ost.c:125` takes one
  IRQ-saving raw lock and reads high, low and high again. This is a
  coherent sampling algorithm if the high register is live and a low
  read only latches a separate buffer. IRQ save excludes ordinary local
  IRQ recursion. The compiled MIPS NMI handler can call diagnostics, and
  `sched_clock` can be used for diagnostics, so source alone cannot dismiss
  reentry in an exceptional context. The hard-lockup detector is disabled,
  and there is no evidence of an NMI or equivalent event interrupting an
  OST read on the KE. The X2000 documentation examined describes separate
  system and event timers but does not establish this high-word and buffer
  behavior across two concurrent readers. An applicable register-level
  specification or counter trace over a low-word rollover, and an event
  and lock-owner trace for a suspected reentry, would resolve different
  parts of the question. [Ingenic OST guide](https://forum.ingenic.com/official-docs/id-698.html?model=72&ver=v1.0)
  [November code and hardware comparison](x2000-kernel-audit-2026-11.md#ost-locking)
- **UNCONFIRMED · IRQ migration at CPU offline.** `xburst2_cpu_disable()`
  in `arch/mips/xburst2/core/smp.c:437` clears the online bit and CPU-local
  CCU masks before migrating IRQs. The descriptor lock and the INTC bank
  lock order serialize mask writes and publish the remaining online bank.
  The DT-wired INTC uses `handle_level_irq`, so a stable asserted source
  can be rediscovered if the new bank reflects the incoming level. The
  source confirms an interval between old-bank masking and new-bank
  unmasking. Neither the routing code nor the reviewed CCU documentation
  proves what happens to already latched peripheral pending state in that
  interval or on the relevant silicon cut. Losing a pending interrupt
  remains unconfirmed. The evidence needed is an applicable per-bank
  pending specification or a controlled delivery trace across the
  transition. [Ingenic peripheral IRQ pending and mask registers](https://www.manualslib.com/manual/2646351/Ingenic-Xburst-2-Cpu-Core.html?page=91)
- **UNCONFIRMED · SDHCI ADMA reserve.** `drivers/mmc/host/sdhci.c:4259`
  provides 257 entries for 128 segments. The KE has 4 KiB pages, supports
  64 KiB ADMA segments and marks the last real entry as END. An aligned
  segment needs at most two entries after the 128 MiB split. That bounds
  aligned requests at 256. The CMD53 caller in `drivers/mmc/core/sdio_ops.c:114`
  makes at most eight 64 KiB segments within the 512 KiB request limit, so
  even allowing an alignment and boundary entry per segment fits. An
  unaligned eMMC segment may need a bounce entry and a split. With disjoint
  physical data extents only one can straddle the sole interior boundary in
  the KE's 256 MiB DRAM, which would fit even if all 128 needed an alignment
  entry. The remaining question is the set of DMA-mapped scatterlists the
  active eMMC callers can actually supply, including overlap or bounce
  behavior. The generic table budget alone supplies neither a counterexample
  nor a full bound for those lists. The exact mapping constraints or a
  benign descriptor-count trace reaching that limit would resolve it.

## Floating-point research and workload evidence

The earlier Fre3nder stress investigation reproduced arithmetic mismatches
under synthetic floating-point workloads, most often with two FP workers.
It observed no lasting system freeze in those runs. The five bounded
Klipper batches produced identical decoded motor-specific command
sequences. That comparison covers those runs and their decoded commands.
The larger unpaced workload exhausted memory and was terminated by the
OOM killer. Host responsiveness returned without reboot. Production
Klipper entered protective shutdown after losing the F005 link, and
printer readiness required the operator's recovery procedure.

The root cause, printing relevance and scope of the FPU anomaly remain
open. The audit established no causal link between those mismatches, the
earlier freeze reports, the memory-pressure episode and any of the kernel
implementation defects here. No CPU frequency, SMT or FPU configuration
change is indicated by this evidence.
[FPU investigation](x2000-fpu-investigation-2026-12.md)
[Klipper workload and recovery](x2000-klipper-load-and-recovery-2026-12.md)

## Static checks and qualification limits

| Evidence level | Actual result |
| --- | --- |
| Independent patch and source replay | PASS for all five SHA-256 digests, the pinned upstream tree, the final result tree, the starting tree and all 58 historical correction result trees. Git whitespace checking passed on each correction delta. |
| Configuration and artifact comparison | PASS for all 329 changed paths relative to upstream, the local kernel/RootFS/OTA SHA-256 lists, the component and composition inputs, the signed OTA members, the KE DTB, the effective config and the matching xImage. Offline DTB decompilation and legacy image CRC checks passed. |
| Non-building compiler and fixture checks | Existing GCC 13.4.0 with recorded target flags and generated headers passed `-fsyntax-only` on 84 MIPS C units covering all correction units and additional linked code. The comparison with the pre-December-corrections tree found 117 inherited diagnostic lines, down from 122. The host logo converter passed syntax without diagnostics on the final source. The existing kernel manifest/digest fixture and six shell syntax checks passed. |
| Compilation and linking | The operator's complete development build succeeded. The existing `vmlinux` is a linked little-endian MIPS ELF and `System.map` provides the inspected initcall order and symbols. The shipped xImage includes the Ingenic decompression stub from `arch/mips/boot/zcompressed`. The separate gzip-wrapped `uImage` target was outside the build evidence. |
| System initialization | Operator-reported A/B deployment, boot in slot A, both online CPUs, clocksource, RTC, HS200 eMMC, partitions, persistence, framebuffer, I²C, watchdog, PDMA, WLAN, USB and SADC registration. Both MCU links were responsive at the two observed times. |
| Functional hardware qualification | Limited to the reported Phase 3 interval. A regular print, sustained WLAN/USB behavior and repeatable display standby/wake require functional observations beyond enumeration. Phase 2 observations have their own image and scope. |
| Long-term and fault-path qualification | Open. Watchdog expiry, standby/deep suspend and fastboot resume, live panel or DPU detachment, PDMA contention/abort, private DMA pools, 4Kn fallback on media, CPU hotplug pending delivery, and the newly identified failure paths were outside the device observations. |

The offline work used the effective KE configuration. Other SoCs, panels,
USB PHY variants, optional gadget functions, the standalone suspend
firmware and the bundled image decoder's internals have only reachability
or interface evidence in this audit. The build-source comparison identifies
the audited inputs and existing binaries. It provides no independent
second compilation or link. Printer runtime observations were supplied by
the operator. Phase 4 performed no device-side validation.
[Phase 3 qualification and exact artifact checks](x2000-kernel-correctness-phase-3-qualification-2026-12.md)

## Recommendation and overall assessment

Close the broad survey at this revision and keep a bounded correctness
follow-up for the demonstrated defects. Prioritize DPU standby and sysfs
ownership, standard I²C transfer and error semantics, and live MSC teardown
because they affect drivers in regular KE use. Keep the RTC alarm race
within any RTC alarm/suspend qualification. Address the optional PDMA,
composer/DMMU, PWM DMA and binary-logo findings before relying on those
paths. The three broader deferred lifetime and transaction fixes are
justified as deferred under the reference operating scope. They need the
specific evidence above before expanding supported use. There is no basis
for a speculative OST, hotplug or ADMA change.

The port is reproducible and has an initialized, operational Phase 3
reference baseline. Full kernel cleanup sign-off still requires the
bounded active-driver corrections and separate practical qualification,
starting with a regular reference print and sustained operation. Preserve
the present boot, A/B, PIO and userspace architecture. Further source
changes or device qualification require an explicit operator decision.
