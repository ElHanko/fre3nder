# Fre3nder X2000 kernel patch correctness audit

## Audit Baseline

The audit was completed on 2026-12-07 for the Creality Ender-3 V3 KE. This
report records the source and artifact state at the time of the audit.

| Item | Audited revision |
| --- | --- |
| Fre3nder `main` | `e3caa028e3e6028db1907d935278970e13f652ad` |
| Kernel release | `7.3.7-fre3nder` |
| Upstream Linux commit | `c75c928bb4af01748aa107d9fb254e7ac79c49a9` |
| Upstream tree | `783e441c1ae43b0e8d533aa5e287820fc20416ef` |
| Applied Fre3nder tree | `204a6276d651c5358af696bcb26cfc6dc72cdfab` |
| Effective configuration | Ender-3 V3 KE, two logical CPUs, CPU hotplug, `PREEMPT`, 4 KiB pages, noncoherent DMA |

Use the [source manifest](../../configs/x2000/sources.json) and
[build entrypoint](../../build/x2000/entrypoint.sh) at the recorded Fre3nder
commit to reproduce the audit state. Kernel paths and line numbers below refer
to the applied tree in this table. The platform and WLAN layers derive from
the public Ingenic X2000 source at `a98c2e1f22e4263ddd4153a4eca4db4dcfd2777b`.
The panel and touch layers derive from NebulaOS/OpenKE at
`88a0e1ecc6ace7c9e4ad99d6fa49e272180fd5a9`. Fre3nder's tree and existing
artifact supply the evidence for applicability to the KE. [Kernel source
provenance](../../docs/licensing-and-provenance.md#buildroot-and-x2000-kernel-provenance)

| Order | File in `patches/kernel/` | SHA-256 at the audit revision |
| --- | --- | --- |
| 1 | `0001-x2000-platform.patch` | `3f0db67f60ce7bde2f32d61b5d8e7dba6f54c8d20ec76680dfda94578a90c12c` |
| 2 | `0002-x2000-display.patch` | `50e4ff298bea856a91183482ef8ed4d6578c6860e50833986601d9072f9c6516` |
| 3 | `0003-x2000-touchscreen.patch` | `830171b824d4756b717548ca956104d2f9431c5de5e70ccc4b48b0a03646dbb1` |
| 4 | `0004-x2000-wlan.patch` | `01a8a472de7235f06630e599ade5645aed9c803c0a2e7c516a97362eb2578085` |
| 5 | `0005-x2000-board.patch` | `dfa519d94e9d2e5a7a1e968f4be00f3dd87294d77d64898de338bb35ae55bfad` |

Starting from the upstream tree, the audit checked every patch digest and
applied the ordered series with `git apply --cached --check` followed by
`git apply --cached` in an isolated index. `git write-tree` matched the
manifest. All 330 distinct affected paths matched the existing build's source
tree byte for byte. The working tree was clean. Each defect received a second
pass through the pinned kernel's callers and API contracts, the pinned
upstream implementation, or the compiled MIPS ELF as applicable.

The audit verified the existing kernel-only bundle against its `SHA256SUMS`.
Its build manifest recorded the same kernel and patch series. These digests
identify the existing artifacts used for the configuration and DTB checks.

| Artifact | SHA-256 |
| --- | --- |
| `kernel.uImage` | `f0925f4dc98828e5201e7ef1a084ea26375668ce12a7a9e88f9b26eac18d86d2` |
| `ender3-v3-ke.dtb` | `715109777440d0178715f0abce6bcbd18a4c4bdf954744e4f9311da4c1e0647f` |
| `effective-kernel-config` | `de74a3a4759b1233af14601c7a1da3454944057f3bd030fdb455b791cd5a0d11` |

## Patch Coverage

| Patch | Components and checks | Result and remaining uncertainty |
| --- | --- | --- |
| `0001` | 325 paths. MIPS boot, ELF, context switch, SMP/IPI, INTC, OST, cache, TLB, DMA, clock providers, driver probe and teardown, storage GPT, DWC2, Kbuild and suspend firmware integration. | All five confirmed defects originate here. The nine December corrections satisfy their individual contracts. Adjacent failure paths remain. The silicon semantics of specific cache, TLB and suspend operations remain **NOT VERIFIABLE**. |
| `0002` | 3 paths. Kconfig and Kbuild, KE panel matching, reset, timing, RGB565, registration and lifetime through `fb_stage`. | The active display path is consistent. Panel removal leaves a callback path into released state. The exact electrical reset and timing limits remain **NOT VERIFIABLE**. |
| `0003` | 3 paths. NS2009 probe and polling, active-low pen-down, SMBus emulation, coordinates and error handling. | The KE path uses a compatible two-message transfer. Short responses, GPIO read errors and configured axis transforms expose **CONDITIONAL DEFECTS**. |
| `0004` | 3 paths. MSC1 power and 32 kHz pinctrl, `REG_ON`, initial scan, late initcall and manual rescan through the MMC core. | The expected power-on sequence is present. Probe failure and host removal can invalidate published references. |
| `0005` | 39 paths. Compiled KE DTB compared with driver matches, MMIO windows, IRQs, clock references, GPIO polarities and pinmux. Changed Kbuild and API call sites checked alongside the existing boot-logo artifact. | The DTB binds the expected drivers and establishes the applicability of the panel, PWM, SADC and USB paths. It enables the internal DPU composer with the V4L2 frontend disabled. |

## Confirmed Defects

### RTC uses uninitialised mutexes during probe

**CONFIRMED DEFECT** · `0001` ·
`module_drivers/drivers/rtc/rtc-ingenic.c:489`, `ingenic_rtc_probe()`.

`ingenic_rtc_enable()` precedes both `mutex_init()` calls. Its unconditional
write to `RTC_HWRSR` goes through `ingenic_rtc_writel()`, which takes
`mutex_wr_lock`. It then takes `mutexlock` during power-detect setup. A
zero-filled allocation does not initialise either mutex. The RTC core can
also call driver operations during `devm_rtc_device_register()`, as shown by
`drivers/rtc/class.c:413`. The existing ELF confirms that the writes precede
both initialisers. This affects the KE's normal RTC probe. Move both
initialisers to the successful allocation path, before register access and
publication of the RTC.

### MSC loses clock references on rate changes

**CONFIRMED DEFECT** · `0001` ·
`module_drivers/drivers/mmc/host/sdhci-ingenic.c:127`,
`sdhci_ingenic_set_clock()`.

Every nonzero rate change obtains a new `mux_mscN` handle with `clk_get()` and
overwrites the prior handle. The successful lookup creates a consumer
reference in `drivers/clk/clkdev.c:86`, and the driver never releases these
handles. Disassembly confirms the lookup in the live callback. MSC0 eMMC and
MSC1 WLAN exercise the callback during enumeration and later rate changes.
The amount of memory lost during reference-printer operation was unmeasured.
Acquire the mux, `ext` and `mpll` once during host probe, check the lookups and
bind the references to the host lifetime.

### The global OST counter stops while sched_clock owns a reader

**CONFIRMED DEFECT** · `0001` ·
`module_drivers/drivers/clocksource/ingenic_core_ost.c:146`, `:206` and `:218`,
`tmr_src_disable()`, `sched_clock()` and `core_clocksource_init()`.

The driver stops the global OST before publishing the Clocksource and
`sched_clock` callbacks. The scheduler installs the reader immediately
(`kernel/time/sched_clock.c:177`), while clocksource selection and enabling
wait for `clocksource_done_booting()` (`kernel/time/clocksource.c:1187`). The
reader therefore returns zero cycles in that interval. After an accepted
clocksource switch away from OST, `change_clocksource()` invokes the old
source's `.disable` while the scheduler's reader remains installed
(`kernel/time/timekeeping.c:1858`). Start the counter before publication and
give both users a running counter for their shared operational lifetime.

### Linux reports the wrong XBurst2 thread topology

**CONFIRMED DEFECT** · `0001` · `arch/mips/xburst2/core/smp.c:297`,
`xburst2_smp_setup()`.

The platform publishes two CPUs without describing them as threads of the
same physical core. The existing ELF contains `smp_num_siblings = 1`, which
makes `set_cpu_sibling_map()` (`arch/mips/kernel/smp.c:105`) populate each
CPU's sibling mask with itself. The KE DTB names both CPUs as XBurst2. The
vendor application note identifies these as two SMT logical CPUs of the main
XBurst2 core and describes the additional XBurst0 separately. This confirms
the previously reported topology defect for the audited build. Scheduler and
stability impact remain unmeasured. Use one physical core ID and distinct
thread IDs in the existing MIPS topology model. [Lumissil AN-X2000-05,
section 3](https://www.lumissil.com/assets/pdf/support/app%20notes/AN-X2000-05%20Designing%20A%20Printer%20with%20X2000.pdf#page=1),
[December FPU research](x2000-fpu-investigation-2026-12.md)

### SADC claims and maps too little of its register window

**CONFIRMED DEFECT** · `0001` ·
`module_drivers/drivers/mfd/ingenic_adc_v13.c:368`, `ingenic_adc_probe()`.

The driver uses the status register offset `0x0c` as the byte count for
`request_mem_region()` and maps that 12-byte reservation. It reads the
status register at offset `0x0c` and writes the clock divider at `0x20` during
normal probe. The ELF independently confirms the 12-byte reservation. The
compiled KE DTB describes `0x32` bytes. The direct MIPS mapping can allow
those accesses on the KE, although the driver has not reserved their
addresses. Claim and map the controller registers used by the parent and
preserve the separate AUX subregions assigned to the MFD children.

## Conditional Defects

### Boot, interrupts and suspend

- **CONDITIONAL DEFECT** · `0001` · SMP, INTC and OST initialise after resource
  failures. `xburst2_prepare_cpus()` (`arch/mips/xburst2/core/smp.c:326`) and
  `core_ost_setup()` (`module_drivers/drivers/clocksource/ingenic_core_ost.c:453`)
  log allocation or IRQ errors and can continue into routines that use
  unavailable per-CPU state. `ingenic_intc_of_init()` (`module_drivers/drivers/irqchip/irq-ingenic-chip.c:344`)
  continues after failed `of_iomap()`, misses the `0` failure result from
  `irq_of_parse_and_map()` and checks the MMIO pointer after IRQ domain
  creation. An OST IRQ lookup failure after two successful mappings leaves
  both windows reserved. Propagate setup failures using the relevant API's
  return convention and unwind acquired resources before using or publishing
  state. The relevant condition is an early allocation, mapping or IRQ failure.

- **CONDITIONAL DEFECT** · `0001` · OST and INTC call sleepable clock
  operations during platform suspend with IRQs disabled. `tmr_src_suspend()`
  and `tmr_src_resume()` (`module_drivers/drivers/clocksource/ingenic_core_ost.c:166`)
  and `arch_suspend_disable_irqs()` and `arch_suspend_enable_irqs()`
  (`module_drivers/drivers/irqchip/irq-ingenic-chip.c:506`) use clock prepare
  or unprepare. The INTC also has a fallback clock lookup there. The second
  pass traced the IRQ state through `kernel/power/suspend.c:452` and the
  CCF mutex through `drivers/clk/clk.c:273`. Acquire and prepare the handles
  in sleepable context, with atomically safe enable and disable operations
  during the Syscore phase. [CCF locking](https://docs.kernel.org/driver-api/clk.html#locking)

- **CONDITIONAL DEFECT** · `0001` · Fastboot suspend copies 500 bytes beyond
  its resume-code array. `load_func_to_rtc_ram()` (`arch/mips/xburst2/soc-x2000/pm_fastboot.c:345`)
  copies 2,816 bytes into RTC RAM. The 579 words in `fastboot_resume_code.hex`
  occupy 2,316 bytes. The ELF symbol size and disassembly independently
  confirm both lengths. In the same fastboot mode, `sys_save()` uses
  `GFP_KERNEL` with IRQs disabled and uses unchecked results. `sys_restore()`
  also leaves the CPM and CCU buffers allocated. Use the actual array size
  within the destination window. Allocate the save buffers before the atomic
  phase and release each one after use. This requires the platform's explicit
  fastboot suspend mode (`arch/mips/xburst2/soc-x2000/pm.c:134`).

- **CONDITIONAL DEFECT** · `0001` · `mips_elf_read_implies_exec()`
  (`arch/mips/kernel/elf.c:339`) applies stack permissions to ordinary read
  mappings. The ELF confirms that RI/XI-capable X2000 sets `READ_IMPLIES_EXEC`
  for binaries with an absent or executable `PT_GNU_STACK`. The pinned
  upstream branch does not set it on RI/XI-capable CPUs. `fs/binfmt_elf.c:1018`
  sets the personality and `mm/mmap.c:360` applies it to read mappings. Restore
  the pinned MIPS RI/XI condition and retain the ELF core's stack handling.

- **CONDITIONAL DEFECT** · `0001` · `prom_init_cmdline()`
  (`arch/mips/xburst2/core/prom.c:25`) counts argument characters and omits the
  inserted spaces from its byte budget. Long multi-argument firmware command
  lines can write past `arcs_cmdline`. Account for argument bytes, separators
  and the final NUL in the same budget.

### I²C, touch and storage

- **CONDITIONAL DEFECT** · `0001` · `i2c_ingenic_xfer()`
  (`module_drivers/drivers/i2c/busses/i2c-ingenic.c:785`) advances `msg` and
  also uses the loop index when looking at the next message. This can read
  outside longer vectors. It programs the target address once, and
  `i2c_ingenic_functionality()` advertises 10-bit addressing without a
  corresponding transfer path. `drivers/i2c/i2c-core-base.c:2253` does not
  restrict these transactions in the absence of adapter quirks. The KE's
  NS2009 uses two messages to the same 7-bit address through the SMBus
  emulation path. Look at the next entry relative to the current pointer and
  describe supported transfer forms through adapter quirks and capability
  bits. [Linux I²C protocol](https://docs.kernel.org/i2c/i2c-protocol.html#combined-transactions)

- **CONDITIONAL DEFECT** · `0001` · The I²C IRQ can outlive a timed-out
  transfer. `xfer_read()` and `xfer_write()` (same driver, `:640` and `:727`)
  reset the controller and return after a timeout. The reset neither masks
  transfer IRQs nor synchronises a running handler. `i2c_ingenic_irq()` at
  `:437` can still use the caller's buffer or signal a late completion. The
  completion API at `kernel/sched/completion.c:158` permits return before the
  producer finishes. This applies to timeouts on the KE's always-clocked
  touch bus. Mask and acknowledge the transfer on abort and synchronise its
  IRQ before ending the buffer's lifetime or reusing the completion.

- **CONDITIONAL DEFECT** · `0003` · The NS2009 mishandles short reads, GPIO
  errors and enabled coordinate transforms (`drivers/input/touchscreen/ns2009.c:77`,
  `:94` and `:160`). `ns2009_ts_read_data()` accepts any nonnegative byte
  count and uses both bytes. `ns2009_ts_report()` treats negative GPIO results
  as true and reports raw axes even when the probe has parsed axis
  transforms. The KE uses fixed two-byte emulation, a local GPIO and no DT
  axis transforms. Require exactly two bytes, retain GPIO errors and use
  `touchscreen_report_pos()` to apply the parsed properties. See
  `drivers/i2c/i2c-core-smbus.c:268` and `drivers/input/touchscreen.c:185`.

- **CONDITIONAL DEFECT** · `0001`, `0004` · MSC1 and its WLAN state are
  published before successful host registration.
  `sdhci_ingenic_probe()` (`module_drivers/drivers/mmc/host/sdhci-ingenic.c:534`)
  links the host into `manual_list` before `mmc_of_parse()` and
  `sdhci_add_host()` can fail or defer. `sdhci_alloc_host()` uses managed MMC
  allocation (`drivers/mmc/host/sdhci.c:4235`). The late initcall can use the
  released state, and host removal leaves the entry linked. `rtc32k_init()`
  can also retain an error pointer that `rtc32k_enable()` uses as a handle
  (`module_drivers/drivers/mmc/host/ingenic_sdio.c:48` and `:145`). Publish
  state following successful registration, return lookup failures and clear
  references before release. Preserve `REG_ON` and rescan ordering on reprobe.

- **CONDITIONAL DEFECT** · `0001` · `sdhci_ingenic_set_clock(0)`
  (`module_drivers/drivers/mmc/host/sdhci-ingenic.c:127`) returns before
  `sdhci_set_clock()` disables the card clock. The SDHCI core records zero in
  software, and the MMC SD-UHS voltage switch requires a hardware clock stop
  (`drivers/mmc/core/core.c:1240`). The audit found no use of that UHS path in
  the KE's selected eMMC and WLAN modes. The same driver's probe uses the
  wrong failure checks for clock handles and `of_iomap()` (`:510` and `:546`).
  Pass the zero rate through to SDHCI and skip the subsequent rate selection.
  Use `IS_ERR()` for clocks and a null check for `of_iomap()`.

- **CONDITIONAL DEFECT** · `0001` · `efi_partition()`
  (`block/partitions/efi.c:728`) computes a GPT fallback end from `get_capacity()`
  in 512-byte sectors. GPT uses logical-block LBAs. A 4Kn medium's fallback
  LBA is therefore out of range and gets rejected. The prior 4Kn fixture and
  the current parser evidence agree. The reference eMMC has 512-byte logical
  blocks. Use `last_lba()` in the fallback and retain the existing Fre3nder
  vendor-partition policy. [November 4Kn finding](x2000-kernel-audit-2026-11.md#open-findings)

### DMA, display and remaining drivers

- **CONDITIONAL DEFECT** · `0001` · A private coherent DMA pool can return
  overlapping or misaligned allocations. `dma_bitmap_find_free_region()`
  (`kernel/dma/coherent.c:177`) skips the search below 32 pages and repeatedly
  marks from page zero. The larger-pool search omits the alignment mask, and
  `__dma_alloc_from_coherent()` drops the pinned upstream's zeroing step. The
  KE DTB declares no private coherent pool. Search the full bitmap with the
  required order alignment, zero the result and match the release to the
  allocation. [Linux DMA alignment guarantee](https://docs.kernel.org/core-api/dma-api-howto.html#using-consistent-dma-mappings)

- **CONDITIONAL DEFECT** · `0001` · DMMU translations can outlive their user
  pages. `dmmu_make_present()` calls `get_user_pages()` with no returned page
  references. `map_node()` stores the PFN and sets `PageReserved`. The
  notifier only handles address-space destruction. Ordinary CPU mapping
  changes can leave a retained device translation. This concerns explicit
  DMMU/composer use. Keep the required DMA page references for the mapping
  lifetime and retire the device translation before unpinning. See
  `arch/mips/xburst2/soc-x2000/libdmmu.c:489`, `:635` and `:685`, and
  `mm/gup.c:2641`. [Linux DMA page pinning](https://docs.kernel.org/core-api/pin_user_pages.html)

- **CONDITIONAL DEFECT** · `0001` · PDMA mixes descriptor state across
  channels. `ingenic_dma_start_trans()`
  (`module_drivers/drivers/dma/ingenic/ingenic_dma.c:662`) uses a static `vd`
  despite per-channel caller locks. The cyclic continuation reads a callback
  through the shared variable. The ELF retains that variable.
  `ingenic_dma_terminate_all()` at `:868` writes status after freeing the
  descriptor for an already stopped slave transfer. Partial allocation at
  `:325` subtracts descriptors from the count before they were added. The
  regular KE UARTs use PIO. Keep `vd` local, use the channel's current
  descriptor and pair count updates with allocation and release.

- **CONDITIONAL DEFECT** · `0001`, `0005` · Display probe mishandles failed
  allocations. The R-DMA and composer descriptor allocators convert the
  `devm_kzalloc()` result to a nonzero KSEG1 alias before checking it
  (`module_drivers/drivers/video/fbdev/ingenic/fb_stage/dpu_ctrl.c:2034`,
  `:2087`). `ingenicfb_init()` copies the boot logo without checking `kmalloc()`
  (`ingenicfb.c:1582`), and `ingenicfb_do_probe()` can return the prior
  success code on composer allocation failure after setting its initialised
  flag (`ingenicfb.c:1326`). The existing ELF includes the logo copy, and the
  KE DTB enables composer support. Check before conversion or copy, propagate
  allocation failures and set the flag after successful registration.

- **CONDITIONAL DEFECT** · `0001`, `0002`, `0005` · Display callbacks and IRQs
  can outlive their resources. `panel_remove()` leaves a global devm pointer
  and live framebuffer callbacks after detachment, so a later blank or resume
  can access released panel state. `dpu_ctrl_exit()` drops the mapping before
  freeing the DPU IRQ. Synchronise panel detachment with framebuffer
  operations and quiesce the IRQ before unmapping. See
  `module_drivers/drivers/video/fbdev/ingenic/displays/panel-ender3-v3-ke-480x272.c:182`,
  `module_drivers/drivers/video/fbdev/ingenic/fb_stage/ingenicfb.c:1465` and
  `module_drivers/drivers/video/fbdev/ingenic/fb_stage/dpu_ctrl.c:2311`.

- **CONDITIONAL DEFECT** · `0001` · RTC teardown loses ownership of the clock
  handle and queued work. `ingenic_rtc_probe()` calls `clk_put()` on a
  `devm_clk_get()` handle that devres will release again on later failure or
  unbind (`drivers/clk/clk-devres.c:12`). `ingenic_rtc_remove()` uses an
  unassigned clock field and frees MMIO and state with IRQ work potentially
  queued. Pair prepare/enable with the managed handle and drain RTC entry
  points, IRQs and queued work before release. See
  `module_drivers/drivers/rtc/rtc-ingenic.c:139`, `:506` and `:587`.

- **CONDITIONAL DEFECT** · `0001` · Watchdog timeout and pretimeout handling
  violate the driver contract. `ingenic_wdt_set_timeout()` compares two
  cached fields that become equal after the first programming, so later
  updates can return success without using `new_timeout`. `.start` arms the
  counter without programming the reported default. Probe also unmasks the
  pretimeout IRQ with `IRQ_SWITCH=0`. Both KE nodes use the same watchdog/TCU
  IRQ, and `ingenic_tcu_interrupt()` skips acknowledging the watchdog flag.
  The pinned watchdog core supplies the new timeout. A running counter
  reaching pretimeout is required for the IRQ effect. Program the requested
  timeout on start and update, and keep pretimeout masked without a handler.
  See `module_drivers/drivers/watchdog/ingenic_wdt.c:129` and `:303`,
  `drivers/watchdog/watchdog_dev.c:368` and
  `module_drivers/drivers/mfd/ingenic-tcu.c:636`.
  [November audit and NebulaOS watchdog evidence](x2000-kernel-audit-2026-11.md#upstream-boundaries-and-remaining-vendor-paths)

- **CONDITIONAL DEFECT** · `0001`, `0005` · PWM publishes incomplete state and
  can misprogram waveforms. `ingenic_pwm_probe()` registers the chip before
  initialising its mutex and returns the wrong status after IRQ request
  failure and unmap. `ingenic_pwm_config()` fails to check the two 16-bit phase
  fields and overwrites the polarity level set by `.apply`.
  `pwm_store_channel()` uses private driver data as a `struct pwm_chip` and
  has no channel-index check. The KE beeper binds the driver. These failures
  concern unsuccessful probe, particular state requests or access to the
  debug attribute. Finish initialisation before publication, propagate the
  IRQ error, check the field sizes and use the actual chip pointer. See
  `module_drivers/drivers/pwm/pwm-ingenic-v2.c:408`, `:714` and `:851`.

- **CONDITIONAL DEFECT** · `0001`, `0005` · SADC failure paths and AUX
  operations violate kernel contracts. Early `ingenic_adc_probe()` errors
  can free uninitialised pointers. `setup_adc_irq()` misses a zero mapping
  failure and assumes contiguous virtual IRQs when passing an IRQ base to
  MFD. The pinned IRQ domain API does not guarantee that layout.
  `ingenic_adc_aux_probe()` registers a stack-backed device name that
  `misc_seq_show()` later reads. AUX read converts a failed or timed-out
  completion into a measurement, ignores the requested read length and
  directly dereferences the VREF ioctl's user pointer. The KE's NS2009 uses
  the separate I²C path. Initialise probe state, pass the actual IRQ domain,
  store the device name for its registered lifetime and handle signed
  errors, lengths and user access. See
  `module_drivers/drivers/mfd/ingenic_adc_v13.c:308`,
  `module_drivers/drivers/mfd/ingenic_adc_aux.c:123` and `:305`, and
  `drivers/char/misc.c:101`.

- **CONDITIONAL DEFECT** · `0001`, `0005` · The GPIO IRQ translator reads an
  unavailable cell. `ingenic_irq_domain_xlate()` accepts two cells and reads
  `intspec[2]` for pull or filter selection. The KE DTB declares two GPIO IRQ
  cells and the IRQ core copies only the provided parameters. The checked
  VBUS GPIO obtains its IRQ through `gpiod_to_irq()` and bypasses OF
  translation. Check for the third cell before using it. In
  `ingenic_gpiolib_register()`, check the bank allocation and unwind already
  registered GPIO chips and chained handlers on failure. See
  `module_drivers/drivers/pinctrl/pinctrl-ingenic.c:861` and `:928`, and
  `kernel/irq/irqdomain.c:853`.

- **CONDITIONAL DEFECT** · `0001`, `0005` · UARTs share a mutable baud-rate
  result. `serial47xx_get_divisor()` writes the common `quot1`, and
  `serial_ingenic_set_termios()` reads it when programming the port. Different
  port locks do not exclude concurrent changes on different UARTs. The ELF
  retains `quot1`. A concurrent update can combine another port's divider,
  UMR or UACR with the current port's settings. Keep the three fields in
  per-call storage. See `module_drivers/drivers/tty/serial/ingenic_uart.c:1025`
  and `:1184`.

- **CONDITIONAL DEFECT** · `0001`, `0005` · DWC2 and the USB PHY have lifetime
  gaps. DWC2 obtains a raw clock handle without releasing it on failure or
  unbind. `dwc2_mode` can survive unbind and its reader then uses cleared
  driver data. The generic PHY path can leave `uphy` null, which
  `dwc2_get_device_properties()` dereferences. The KE uses the legacy PHY.
  With a gadget bound during PHY removal, a VBUS IRQ can queue work again
  after `cancel_delayed_work_sync()` and before devres removes its IRQ. Bind
  the clock and attribute to the driver's lifetime, check `uphy` and quiesce
  the source of queued work before draining it. See
  `drivers/usb/dwc2/platform.c:221`, `:403` and `:586`,
  `drivers/usb/dwc2/params.c:548` and
  `module_drivers/drivers/usb/phy/phy-ingenic.c:224` and `:628`.

- **CONDITIONAL DEFECT** · `0001` · PLL registration and rate changes lose
  errors. `_ingenic_clk_register_pll()` registers a provider with a nonzero
  count after table allocation fails. A later rate lookup uses the missing
  table. The PLL and CGU rate-change callbacks discard hardware timeouts.
  The previous CGU fix covers the separate `.enable` callback. The pinned
  CCF rate-change path (`drivers/clk/clk.c:2507`) also discards the provider's
  `.set_rate()` return, so changing the return alone is insufficient to
  preserve the hardware transaction. Stop provider registration on failed
  table allocation and handle a programming failure before discarding the
  prior setting. See `module_drivers/drivers/clk/ingenic-v2/clk-pll-v1.c:90`
  and `module_drivers/drivers/clk/ingenic-v2/clk-div.c:98`.

- **CONDITIONAL DEFECT** · `0001`, `0005` · `ReadPic()` in
  `scripts/pic2logo.c:48` checks `stbi_info()` and then uses the unchecked
  `stbi_load()` result. A file with readable metadata and a failed decode
  reaches the output loop. The current 480×272 PNG is represented in the
  existing build artifact. Return a decode error before opening the output.

## Unconfirmed Findings

- **UNCONFIRMED FINDING** · The OST raw reader uses a global raw spinlock.
  IRQ-save protects against ordinary local interrupt recursion. Re-entry
  via exception diagnostics remains plausible. No event trace ties such a
  path to a freeze on the audited KE stand. High/low sampling under
  simultaneous reads depends on the hardware register semantics. See
  `module_drivers/drivers/clocksource/ingenic_core_ost.c:125`.
  [November OST analysis](x2000-kernel-audit-2026-11.md#ost-locking)

- **UNCONFIRMED FINDING** · The effective affinity update is present. Whether
  vendor migration can lose an already asserted hardware interrupt during
  CPU offline remains open. See
  `module_drivers/drivers/irqchip/irq-ingenic-chip.c:426` and
  `arch/mips/xburst2/core/smp.c:396`.

- **UNCONFIRMED FINDING** · The SDHCI 128 MiB boundary split can add a
  descriptor. The generic table also budgets alignment descriptors. The
  audit did not establish a block request that exceeds this table under the
  active segment, size and alignment constraints. See
  `drivers/mmc/host/sdhci.c:764` and `:4259`.

## Verified Implementations

All nine corrections from the preceding December review were rechecked in
the applied source against current callers. Each row is a
**CORRECT IMPLEMENTATION** within the stated scope.
[December corrections and commits](x2000-kernel-audit-fixes-2026-12.md#confirmed-findings-and-corrections)

| Correction | Result |
| --- | --- |
| PLL rate table | Five entries precede the zero-rate sentinel. The programmed tuples give 1,500, 1,200, 800, 600 and 300 MHz from a 24 MHz input. |
| MSC divider table | All 256 eight-bit encodings are present, with divisors 4 through 1,024 in steps of four and a separate zero terminator for the CCF iterator. |
| PLL `clk_init_data` | Zero-initialised structure with flags from the provider descriptor. |
| CGU enable timeout | `.enable` returns the wait result after releasing the register lock and restoring IRQ state. |
| Idle IRQ state | The ELF shows `sync` and `wait` in `ingenic_wait_irqoff()`. The generic idle path enables IRQs after `ct_cpuidle_exit()`. |
| INTC effective affinity | Domain mapping, explicit affinity updates and vendor migration publish the chosen bank. Both runtime writers use the INTC lock. Requests without an online CPU fail before bank access. |
| OST CPU map | The KE DTB's `<0 0>` and `<1 0x100>` pairs fit exactly. The limit is checked before the first write of a surplus pair. |
| INTC CPU map | Both KE pairs fit. The last valid offset no longer raises an overflow warning. |
| OST MMIO errors | Both mappings use `IS_ERR()` and preserve the original error. A failed second mapping unmaps and releases the first window. |

- **CORRECT IMPLEMENTATION** · The compiled KE DTB assigns panel reset to
  PB16, backlight to PC22, the beeper to PWM3/PC03, pen-down to PC15 and
  WLAN `REG_ON` to PD4. UART3 is disabled where I²C4 owns the shared pins.
  The TFT drives RGB565 from a 32-bpp framebuffer. `fb_stage` recalculates
  the panel clock from 540 × 332 × 60, approximately 10.76 MHz. These
  assignments match the checked call sites and documented board evidence.
  [Display qualification](display-qualification.md),
  [Current display design](../../docs/display.md)

- **CORRECT IMPLEMENTATION** · The earlier L2 DMA, UART PIO and MSC
  instance corrections are present. On XBurst2, `DMA_FROM_DEVICE` and
  `DMA_BIDIRECTIONAL` reach CPU-side invalidation including the retained L2
  operation. `DMA_TO_DEVICE` skips post-DMA invalidation. The UART PIO FIFO
  uses the port lock and handles deferred SysRq after unlock. MSC0 and MSC1
  select their own CPM registers. [November fix integration](x2000-kernel-fix-integration-2026-11.md)

## Audit Limitations

- **NOT VERIFIABLE** · The OST latch, the cross-thread effect of individual
  XBurst2 cache and TLB instructions, DDR and PHY state through suspend, and
  complete RTC-RAM resume behaviour require hardware evidence. The cause of
  the documented synthetic FPU discrepancies remains unresolved.
  [FPU investigation](x2000-fpu-investigation-2026-12.md)
- **NOT VERIFIABLE** · All 330 paths were inventoried. The detailed analysis
  concentrated on the active KE call paths and the kernel interfaces they
  use. Inactive SoC, panel and PHY variants, the separate `zcompressed`
  target and standalone suspend firmware received reachability and selected
  interface checks. The bundled `stb_image` headers were considered through
  their caller contracts. Full functional qualification of these areas
  remains outside the evidence.
- The audit used source review, existing binary artifacts and offline checks.
  A new kernel build, device execution of failure paths, and verification of
  the installed image were outside the audit. Temporary replay data stayed
  in the project's ignored local workspace.

## Final Assessment

The RTC initialisation, MSC clock references and shared OST lifetime affect
ordinary boot or operation. The SMT description and SADC reservation are
also demonstrably wrong, with user-visible effects still unmeasured. I²C
abort, WLAN probe and display probe failures matter most among the
conditional defects because the same KE configuration uses those drivers
routinely and the defects can compound a failure.

Five short Klipper runs in earlier research produced identical motor-specific
command sequences. The full workload attempt exhausted memory, interrupted
availability and triggered a Klipper protective shutdown. The host recovered
without an operating-system restart. The relation between any audit finding
and that event, the synthetic FPU discrepancies or earlier freezes remains
unestablished. [Klipper workload and recovery record](x2000-klipper-load-and-recovery-2026-12.md)
