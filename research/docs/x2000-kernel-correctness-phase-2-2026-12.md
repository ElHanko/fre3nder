# Fre3nder X2000 kernel correctness audit phase 2

## Source and qualification baseline

Phase 2 was implemented on 2026-12-07 for the Creality Ender-3 V3 KE. The
original audit records the investigation at Fre3nder commit
`e3caa028e3e6028db1907d935278970e13f652ad` and applied kernel tree
`204a6276d651c5358af696bcb26cfc6dc72cdfab`. Phase 2 starts from the
operator-qualified Phase 1 development revision, Fre3nder `2026.7.a` at
`91858be78ac6ee6ab4182e515021a31526743e9e`. The two existing Phase 1 build
bundles agree on the source, kernel, DTB and effective configuration. The
runtime observations apply to the reference printer and the observed interval.
[Original correctness audit](x2000-kernel-deep-correctness-audit-2026-12.md)
[Phase 1 qualification and artifacts](x2000-kernel-correctness-phase-1-2026-12.md)

| Item | Verified value |
| --- | --- |
| Kernel release | `7.3.7-fre3nder` |
| Pinned upstream Linux commit | `c75c928bb4af01748aa107d9fb254e7ac79c49a9` |
| Pinned upstream tree | `783e441c1ae43b0e8d533aa5e287820fc20416ef` |
| Qualified Phase 1 applied tree | `47e1e29dfd15825083ae18aa2edae3f6ca972b82` |
| Phase 2 implementation head | `d48fe651af5070f2036b7c91d67ab7e9f87456b2` |
| Phase 2 applied tree | `9f0e12c68503d753518d7b49b3fcadf1062cb24b` |
| Published tag `2026.6` | `0775966a400b44f1c054d930d0fb67a89b33d535` |

The five patches retain their published order, roles and provenance. The
manifest contains the new payload digests and applied tree. Linux, Buildroot,
the compiler, DT and kernel configuration retain their Phase 1 pins.
[Productive source manifest](../../configs/x2000/sources.json)
[Kernel source provenance](../../docs/licensing-and-provenance.md#buildroot-and-x2000-kernel-provenance)

## Status of the original findings

### Confirmed defects qualified in Phase 1

| Original defect | Phase 1 commit | Phase 2 source recheck |
| --- | --- | --- |
| RTC used uninitialised mutexes | `dc38c91` | Both mutexes are still initialised before register access and IRQ registration. |
| MSC lost clock references on rate changes | `ed2e531` | The rate callback still uses the per-host mux, external clock and MPLL handles acquired at probe. The host now balances the separate divider and gate enables. |
| Shared OST counter could stop while `sched_clock` used it | `24936a6` | The global counter starts after successful resource setup and before publishing either reader. Clocksource selection leaves that shared counter running. The existing clocksource suspend and resume callbacks retain their original semantics. |
| Wrong XBurst2 thread topology | `2fc0987` | The two hardware threads still share one MIPS core identity. The SMP failure paths leave the existing successful topology description intact. |
| SADC parent claimed and mapped too little MMIO | `91858be` | The parent still maps the full register window and reserves the control ranges on both sides of the six separate AUX data resources. Each AUX child claims its own halfword. |

### Conditional defects

The line numbers refer to the first line of each finding in the original
audit. Every correction below passed the full ordered patch replay and the
available MIPS syntax checks. The verification section records the checks and
the distinction between static evidence and hardware qualification.
[Original conditional defects](x2000-kernel-deep-correctness-audit-2026-12.md#conditional-defects)

| Audit line and finding | Status and commits | Verified contract and correction |
| --- | --- | --- |
| 146 · SMP, INTC and OST initialise after resource failures | Corrected in `3e51608`, `a724f1f`, `3377c3b` | SMP prepares the possible CPUs' mailbox mappings, trampoline and IRQ before enabling mailbox delivery and unwinds partial setup. CPU bring-up stops if no trampoline was prepared. INTC checks both mappings, signed IRQ lookup, the legacy domain and the per-CPU action, then unwinds on failure. Since the primary controller is mandatory, its top-level initializer stops boot with the original error after cleanup. OST checks both mappings, the signed IRQ, clock enables and per-CPU IRQ registration before publishing timer state. Failure releases all resources acquired so far. The successful boot sequence retains both logical CPUs, vendor IRQ routing, the existing early clock fallback and the shared timer. The pinned clocksource registration helper returns zero along its entire registration path. |
| 158 · Sleepable OST and INTC clock operations in the IRQ-off platform suspend path | Deferred by scope | The original Syscore finding still applies. Phase 2 leaves those callbacks and platform sleep ordering untouched. |
| 169 · Fastboot resume-code copy and save-buffer lifetime | Deferred by scope | The archived array-length evidence and buffer findings stand. |
| 180 · MIPS ELF read-implies-execute behavior | Deferred by scope | The archived ELF and RI/XI behavior stands. |
| 188 · PROM command-line accounting | Deferred by scope | The archived finding about the separator and terminator budget stands. |
| 196 · Ingenic I²C message-vector handling and unsupported capabilities | Corrected in `fda320b` | Lookahead is relative to the current message. The adapter rejects zero-length messages, target changes and unsupported flags before I/O, retains supported same-direction no-start continuations and advertises the implemented seven-bit and SMBus functions. The KE touchscreen's two-message transaction remains supported. |
| 208 · Ingenic I²C IRQ can outlive an aborted transfer | Corrected in `996834b`, `a663332` | The reset waits for the private IRQ handler, masks the controller, clears pending causes and restores the controller before another transfer. Failed recovery requires a reset before reuse. FIFO and command errors reach the transfer caller. The second pass also found that probe could install the IRQ before the completion and controller were ready. Probe now sets them up first, and removal drains the adapter and IRQ before dropping the always-on clock. |
| 218 · NS2009 short reads, GPIO status and transforms | Corrected in `3e6f4a9` | A sample requires exactly two bytes. Negative GPIO results stay errors. The standard touchscreen helper applies the parsed axis properties. Pen-down polarity, coordinate transport and the KE's default axis orientation remain the same. |
| 228 · MSC1 and WLAN published before host registration | Corrected in `a54932c` | Host publication follows successful MMC and SDHCI registration. Clock, mapping, GPIO and pinctrl errors reach probe, including deferred probe. List and WLAN state are serialized and withdrawn before resource release. The board keeps its 32 kHz, MMC power, `REG_ON`, delay and rescan sequence. A successful later probe runs the same sequence if the late initcall has already passed. |
| 240 · SDHCI zero-rate request and probe error conventions | Corrected in `5516d87`, `a54932c` | The zero rate reaches `sdhci_set_clock()` so the card clock actually stops. Nonzero rates retain existing parent selection and timing. Probe uses error-pointer checks for clocks and the managed platform MMIO resource API. |
| 250 · GPT fallback on 4Kn media | Deferred by scope | No change to the partition parser or the archived applicability limits. |
| 260 · Private coherent DMA pool boundary | Deferred by scope | The relevant pool code retains its audited behavior. |
| 269 · DMMU mapping lifetime | Deferred by scope | The DMMU code and its resource ownership remain outside this correction set. |
| 279 · PDMA descriptor ownership and lifetime | Deferred by scope | The descriptor implementation retains its audited behavior. |
| 290 · Display probe allocation failures and premature publication | Corrected in `f007c78`, `4e55ae2`, `11925b4` | The driver checks all three descriptor allocations before applying the KSEG1 alias. Composer failures return errors and partial state is released. Framebuffer registration follows display setup and the initialized flag follows successful registration. Failure to copy the optional built-in logo leaves the framebuffer available. The runtime logo copy retains the existing image and format. |
| 301 · Display callbacks and IRQs outlive their resources | Corrected for the KE callback and controller IRQ paths in `f007c78`, `4e55ae2`, `645c264`, `d48fe65`. Live framebuffer teardown and panel reattachment remain deferred. | The built-in KE panel serializes callbacks with detachment and clears the GPIO state before devres releases it. DPU and DSI IRQs are quiesced before releasing their mappings and DSI work is drained. Framebuffer and sysfs publication are withdrawn before controller resources are released. Display blanking keeps the IRQ masked while the clocks are gated and balances clock ownership across repeated transitions. The separate platform suspend findings remain open. |
| 311 · RTC clock ownership and queued IRQ work | Corrected in `b4a2da0` | The enabled clock, MMIO, IRQ and RTC class device use ordered resource management. Remove prevents new work and waits for pending work to balance its IRQ disable. The register cleanup masks the alarm and update interrupts without stopping the RTC counter. The Phase 1 locks, backup-power assumptions and NTP handling remain intact. |
| 320 · Watchdog timeout and pretimeout | Deferred by scope | The existing watchdog and TCU behavior retains the archived qualifications. |
| 335 · PWM incomplete registration, waveform fields and channel arguments | Corrected in `74865e5`, `a7663df`, `443afac` | The provider publishes after initializing its mutex, clocks and IRQ. The full-width PWM request is checked before updating registers. Each phase must fit its 16-bit field and the common-mode waveform persists the requested polarity. The existing debug controls check the channel indices and use the registered chip. The beeper's normal polarity, selected PWM channel and divider policy are retained. |
| 347 · SADC probe and domain mapping, AUX misc and I/O lifetime | Corrected in `adec4d5`, `f0c4007` | The parent initializes state before requesting its IRQ and supplies the domain to MFD with one hardware IRQ per child. A zero mapping unwinds registration. The parent dispatches active IRQs by hardware number and removes children before releasing the IRQ, mappings, clock and MMIO. AUX has stable names, initializes the completion before publishing the misc device, and retains open-file state after detachment. It checks read length, propagates signed wait results and uses `get_user()` for VREF. Little-endian halfword reads stay inside each child claim and select the same sample bytes. Channel count, sampling format and nominal VREF remain as configured. |
| 363 · GPIO reads an absent IRQ cell and leaves partial banks registered | Corrected in `24737c2`, `7cda5b1` | Two cells carry the pin and trigger. Pull and filter options are read only if the third cell exists. Probe checks bank allocation and bank count, prepares locks and IRQs before bank publication, and unwinds gpiochips, chained handlers and domain mappings. The parent controller's IRQ mappings and the KE's separate GPIO descriptor format are retained. |
| 374 · UARTs share mutable baud-rate parameters | Corrected in `8edfee8` | Each termios call owns its divider, UMR and UACR storage. The existing lookup and calculation populate all three fields before the same per-port locked register writes. The UART PIO and SysRq handling are retained. |
| 383 · DWC2 and Ingenic PHY lifetime gaps | Corrected in `079c665`, `8c16002`, `4e36cc1` | DWC2 manages the clock reference and publishes the mode attribute with its driver lifetime. The generic PHY path tolerates an absent legacy PHY. A device link orders the DWC2 consumer before its legacy PHY on unbind. Gadget detachment blocks new VBUS work for the old gadget and drains existing work. Probe failure and PHY removal release the GPIO IRQs before pending work, private PHY state and mappings. The existing host, VBUS and gadget wiring is retained. |
| 396 · PLL registration and rate-change error handling | Registration corrected in `68c4cc3`. PLL and CGU rate-change timeouts deferred. | Failed v1 table allocation prevents provider registration. A registration failure releases the table. The pinned CCF `clk_change_rate()` calls the provider's `.set_rate()` without using its return value, and can already have changed parents or notified consumers. A provider errno alone cannot roll back that transaction. A broader CCF decision and evidence for a safe hardware restoration sequence are required. The earlier CGU `.enable` timeout fix is intact. |
| 408 · Logo converter uses an unchecked decode result | Deferred by scope | The converter and its output contract keep their archived behavior. The boot-time framebuffer logo allocation is covered by the separate display finding at line 290. |

### Unconfirmed findings and verified implementations

| Original item | Status after Phase 2 |
| --- | --- |
| Unconfirmed OST locking and latch semantics | Open. The reader and its locking retain the original audit status. |
| Unconfirmed INTC migration during CPU hotplug | Open. Initialization cleanup keeps the existing affinity and migration mechanism. |
| Unconfirmed SDHCI ADMA descriptor reserve | Open. The boundary split and table sizing retain the original audit status. |
| Correct PLL table and `clk_init_data` | Retained. The five rates, terminator and initialized flags appear in the applied tree. |
| Correct MSC divider table | Retained. The supported 256 encodings and terminator are byte-identical to Phase 1. |
| Correct CGU enable timeout | Retained. The provider's earlier lock release, IRQ restoration and error reporting are unchanged. |
| Correct idle IRQ state | Retained. The idle path and its sync and wait sequence are byte-identical to Phase 1. |
| Correct INTC effective affinity | Retained. Domain mapping and the synchronized runtime affinity paths are still present. |
| Correct OST and INTC CPU maps | Retained. Both existing KE CPU pairs and their bounds remain in the applied source. |
| Correct OST MMIO error convention | Retained. Both mapping failures preserve their errors and a failed second mapping unwinds the first. Phase 2 extends the cleanup to later failures. |
| Correct KE DTB assignments and TFT timing | Retained. DT sources and config are unchanged. The panel reset and backlight wiring, beeper, pen-down, WLAN line, UART3 pin sharing and RGB565 timing retain the original evidence. |
| Correct L2 DMA, UART PIO and MSC instance selection | Retained. The L2 path is byte-identical. UART IRQ and PIO code and the MSC instance-to-CPM selection were rechecked in the applied diff. |
| Original hardware limitations | Open. OST latch timing, cross-thread XBurst2 cache and TLB effects, DDR and PHY state through suspend, full RTC-RAM resume behavior and the cause of the synthetic FPU differences still require evidence. Phase 2 changes neither CPU rate nor hardware thread availability. |
| Original reachability limitations | Retained. Inactive SoCs, panels and PHY variants, standalone suspend firmware, the compressed boot target and the bundled image decoder lack full functional qualification. |

Panel hot reattachment and unloading a modular panel need a symmetric
registration lifetime between the framebuffer and panel drivers. The KE
build links its panel in. The Phase 2 callback fix protects the built-in
panel's GPIO state on detach. Fully tearing down the DPU with open framebuffer
files or mapped video memory also requires coordination with the fbdev
reference and DMA lifetimes. Those paths are outside the local callback and
IRQ correction. The controller still relies on the vendor quick-stop
sequence. Recovery if the hardware fails to stop requires additional hardware
evidence. The vendor LVDS and MIPI variants have no KE runtime evidence.

The archived workload and FPU reports retain their original interpretation.
This audit provides no evidence linking the observed overload and recovery,
earlier freezes or synthetic FPU results to a Phase 2 defect.
[Workload and recovery record](x2000-klipper-load-and-recovery-2026-12.md)
[FPU investigation](x2000-fpu-investigation-2026-12.md)

## Static verification

- Each of the 27 kernel commits matched its manifest's full five-patch replay
  and digest set. The second pass replayed Phase 1 and every correction from
  each committed manifest in a separate Git object store and index. It
  verified the upstream tree, the ordered patch hashes, the per-commit
  result tree and whitespace on the applied source changes. The final applied
  diff contains 27 paths, including five headers.
- The existing MIPS GCC 13.4.0 rechecked all 22 changed translation units
  using the qualified development configuration and saved compilation flags
  with output generation replaced by `-fsyntax-only`. The check read the
  corresponding pinned source and local headers for both the Phase 1 and
  Phase 2 variants. GCC reported 27 existing diagnostics and zero new
  diagnostics. The existing warnings were in SMP (5), OST (3), INTC (4),
  WLAN (3), SDHCI (3), pinctrl (5), UART (2) and DPU (2).
- The repository's kernel manifest and digest fixture passed. The static and
  mocked cache portion of `tests/test-x2000-buildroot` passed, including 20
  F005 fixture cases and seven identity cases. Six X2000 build and fixture
  scripts passed `sh -n`. The unrelated RootFS staging and signing portion
  of the repository fixture was outside this run.
- Linux `checkpatch.pl` reported three continuation-indentation errors in
  lines carrying the existing Vendor USB PHY indentation and 16 advisory
  style warnings across the applied delta. These diagnostics remain under
  this phase's scope restriction on style edits. Git's whitespace checks
  passed and MIPS GCC accepted the affected code.
- The second source review checked the five Phase 1 invariants, the nine
  earlier December fixes, the remaining IRQ and work lifetimes, and the
  boundary between the SADC parent and its six child resources. The original
  audit and the `2026.6` tag were verified against their starting versions.
  All validation here was offline. Phase 2 has no compiled, linked or
  hardware-qualified image.

## Manual runtime qualification

The smallest relevant manual build is
`scripts/build-x2000 --kernel-only --develop`. It should produce a development
`kernel.uImage`, KE DTB, effective kernel configuration, manifest and checksums
under `kernel-only/`. The manifest should record the Phase 2 applied tree and
the kernel identity `7.3.7-fre3nder`. Use the project's existing A/B and access
checks when the operator chooses to deploy.
[Kernel-only artifact contract](../../docs/build.md#partial-builds-and-reuse)

| Area | Manual qualification on the reference KE |
| --- | --- |
| Boot, SMP, INTC and OST | Check that both CPUs are online as siblings `0-1`, that `jz_clocksource` selects and `sched_clock` initializes, and that timer delivery, elapsed time and IRQ error counts are consistent during idle and activity. |
| I²C and touchscreen | Check repeated touch and pen-up events, coordinates across the panel and normal input after idle. Qualify error recovery separately on appropriate test hardware. |
| MSC and WLAN | Confirm eMMC stays in HS200, regression-check storage and the device's SDIO enumeration, then check WLAN association and traffic. A dedicated WLAN qualification should exercise ordinary reprobe behavior without disturbing the eMMC controller. |
| Display and PWM | Check the boot logo, RGB framebuffer, blank and unblank cycles, and the beeper. If alternate PWM polarity or period limits are needed for qualification, measure the output on suitable test hardware. |
| RTC and SADC | Confirm RTC reads advance, NTP still supplies wall-clock time, and all six AUX devices register. Check AUX measurements against an appropriate known reference and observe the control and data reservations. |
| UART, USB and the printer workload | Check the two MCU connections and host-side invalid and retransmitted byte counters. Confirm USB camera streaming and Ethernet operation, then compare Klipper and Moonraker readiness with Phase 1. |
| Remaining boundaries | Full platform sleep and wake, auxiliary variants and long-duration workloads require separate qualification. The Phase 1 observations apply only to the earlier implementation. |

## Ordered replay record

| Fre3nder correction commit | Applied kernel tree |
| --- | --- |
| `3e51608` | `97ff1be51de9356e4849b8b3fc65bc722e3a71b8` |
| `a724f1f` | `9d4fc16a773910cf4e63983750678e264cdfe167` |
| `3377c3b` | `40aad3b7dc0c5804ba7c04a77d47dfc418aac706` |
| `fda320b` | `e94caebb67e1ee903aa27bbf13f5940516c4ec45` |
| `996834b` | `cc68066683c0ecdc4baf05227224af6a2b701136` |
| `3e6f4a9` | `10781fc3e52711333c1044e4dac47356c4a2319b` |
| `8edfee8` | `b874901c4f2902c8f177ac2d782121708400df5f` |
| `68c4cc3` | `3a82293da24cf2aaf91b8312079babd38ef44077` |
| `5516d87` | `757dc985a872204df94cab4a847a68f2886c9650` |
| `b4a2da0` | `44db923c9b645324ccf81252ba44d4cfa9922c7e` |
| `079c665` | `3d7d97c18e12c7a1d440dc9cfd056ec43ec68b50` |
| `8c16002` | `58a8dfa341b91182f6b4b0c129d54952aea2c7cf` |
| `74865e5` | `0d7b22ecb86feecaa3c81fdc178fa6f0abd0d960` |
| `24737c2` | `a7e10ebb70bc7b57305599ce7d5004f82b4f1996` |
| `adec4d5` | `b32cb22b8630b21bf9ac96fd846c1a2505a331f5` |
| `f0c4007` | `b4dcd64dc5f89762a5e2686fc5e04327e75faea6` |
| `a54932c` | `60d100a70fbdcbc170433649e8ac691b3ebeec8c` |
| `a7663df` | `6c858dc4f8be759ba1ecbc46698d166b869e35fd` |
| `443afac` | `b51177a7a2b29a578108447646115131e0c7deb9` |
| `7cda5b1` | `117e003012175d4c13489932ae83f744a07ecc72` |
| `4e36cc1` | `173f8ab28f0a1e1b912b8ee071d95391031682e9` |
| `f007c78` | `bd562971e1a36cf1cb441e15f9c4f6a70664c029` |
| `4e55ae2` | `e4bf6d04e65a581ec0675f44fbdbb48fd5e8b5c6` |
| `645c264` | `0f21d5455d83cceed4893fc9dbc97807e934d681` |
| `11925b4` | `8b73718fe0cd9912377c6e3ca7eccf699f237244` |
| `a663332` | `f880c9b739960b9df70c801394d71d865704dec8` |
| `d48fe65` | `9f0e12c68503d753518d7b49b3fcadf1062cb24b` |

| Patch in order | SHA-256 |
| --- | --- |
| `0001-x2000-platform.patch` | `2bee50b2c0b457e8e9dadd9ca5751f09bc19809e5e66693008a2e7b9ef83887d` |
| `0002-x2000-display.patch` | `50e4ff298bea856a91183482ef8ed4d6578c6860e50833986601d9072f9c6516` |
| `0003-x2000-touchscreen.patch` | `c44bb5af6fb0d99f0995962ca1345a4627a6dcf287b91c8d12b8830da702fd33` |
| `0004-x2000-wlan.patch` | `3a889e8af4decdaf5a081886a46c119aaa8a11a5a1e30e37d1a04323192d33a9` |
| `0005-x2000-board.patch` | `fc702873a5f7cb5fdf0e529df90146280d85d7af9a2bc7ff9f4f63e61d1a8912` |
