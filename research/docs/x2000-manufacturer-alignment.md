# X2000 Platform – Manufacturer Reference Analysis and Integration

This report compares the Creality Ender-3 V3 KE with the Ingenic X2000 SDK and
the productive Fre3nder Linux 7.3.7 tree. **Integrated** means the change is
present in that tree or its effective configuration. A candidate is not an
implementation, and an observed stock setting is not a requirement for every
board using the same SoC.

## Comparison basis

- **Creality stock (F005, Linux 4.4.94):** V1.1.0.15 kernel and SquashFS from
  the archived A slot (`p5`/`p7`); V1.1.0.12 kernel and SquashFS from the
  official recovery package, corresponding to the archived B slot (`p6`/`p8`).
  The root filesystems identify their releases in `/etc/ota_info`. The two
  embedded DTBs were extracted from the inner gzip streams of the CRC-checked
  kernel payloads, parsed, and found byte-identical (27,690 bytes, SHA-256
  `816aa110c6cbec398da3fc3b1d8ffe3e847f996389be71b71829a8206f286a88`).
  Equality applies to the embedded DTB, not to the full images or to bootloader
  fixups. See [Creality's KE downloads](https://www.creality.com/download/creality-ender-3-v3-ke),
  the [official recovery material](https://github.com/CrealityOfficial/Ender-3_V3_KE_Annex/tree/main/firmware%20recovery%20tool),
  and the [archived slot comparison](storage-layout.md#ab-behavior).
- **Ingenic:** the historical [6.6.18-RT23 SDK delta](../x2000-kernel/vendor-baseline-port/README.md)
  from [`a98c2e1f22e4263ddd4153a4eca4db4dcfd2777b`](https://github.com/Llixuma/ingenic-linux-kernel6.6-x2000-v1.0-20250221/commit/a98c2e1f22e4263ddd4153a4eca4db4dcfd2777b),
  and the individual Ingenic commits preserved on
  [K1 Debian's `ingenic-master`](https://github.com/k1-debian/linux/tree/ingenic-master).
  The later commits concern multiple reference boards; their presence there
  does not establish that Creality shipped them. Linux source is referenced
  under its [kernel licensing terms](https://github.com/k1-debian/linux/blob/268722060e121a9cf4ce27ee257e935df40edc01/COPYING);
  no stock firmware, modules, or script bodies are reproduced here.
- **Fre3nder:** the [source manifest](../../configs/x2000/sources.json#L13) pins
  upstream `c75c928bb4af01748aa107d9fb254e7ac79c49a9` and result tree
  `93f6126e561e27ac6029ee087044b5d5a0fe5b6d`. The original comparison used
  `bdb409fd99c10fa8d16c46467229a736735cb845`. The current tree also includes
  the native MIPS32 ELF personality reset and the KE Port E alignment
  described below. The comparison uses the result trees and effective
  kernel configuration, not the SDK defconfig alone.

## DDR arbitration

On V1.1.0.15, BusyBox init runs `/etc/init.d/rcS`, which invokes the numbered
start scripts. `/etc/init.d/S05cpu_reg` writes the two DDR-controller registers
below in its `start` branch, before the stock module startup script. The
examined V1.1.0.12 root filesystem has no `S05cpu_reg`; this does not establish
its bootloader or final controller state. The settings below are stock **write
values**, not reset values.

| Register | Physical address | V1.1.0.15 write value | Fields reproduced by Fre3nder |
| --- | --- | --- | --- |
| CCHC6, CPU port | `0x13012038` | `0x884040c0` | Set bits 7 and 6 to enable the write and read bandwidth limits. Leave the existing thresholds and other fields unchanged. |
| CCHC3, DPU/CIM port | `0x1301202c` | `0x88404001` | Set bit 0, the port-priority bit. Do not select the separate transaction fixed-priority fields. |

The field meanings come from the [Ingenic-derived DDRC definitions](../../patches/kernel/0001-x2000-platform.patch#L5441).
The [Fre3nder board implementation](../../patches/kernel/0005-x2000-board.patch#L122)
applies masked read-modify-writes only for `creality,ender-3-v3-ke`, before
platform devices are populated. This is a Fre3nder implementation of the
Creality policy, not a copy of the userspace script or a generic X2000 default.
It does not change DDR clocks, refresh, geometry, PHY calibration, or CCU MSCR
prefetch controls. The policy enables the CPU limits at the existing thresholds
and gives display/capture traffic higher arbitration priority; no throughput
or timing guarantee is inferred from those bits.

## RAM reservation and display DMA

The stock DTB has no RAM `memory` node or FDT-header reservation entries. Its
`/reserved-memory/reserved_mem@0x5000000` node nevertheless sets aside **48 MiB**
at physical `0x05000000`–`0x07ffffff` (inclusive). It is a `shared-dma-pool`
referenced by `/md_rmem` (`ingenic,md-rmem-src`), not a default CMA pool; the
node has neither `linux,cma-default` nor `reusable`. The
[stock boot configuration](system-inventory.md#boot-and-init) declares 256 MiB
with `mem=256M@0x0`. The carveout explains 48 MiB of the difference between
declared RAM and Linux-usable memory, not all of it. Usable memory also excludes
kernel and other early allocations. The DTB does not specify their exact split.

In the V1.1.0.15 modules, `rmem_manager.ko` attaches its source device to the
DT pool and uses `dma_alloc_from_coherent()` in its aligned allocator.
`soc_fb.ko` calls that allocator from `jzfb_register_lcd()` and maps framebuffer
PFNs to userspace in `jzfb_mmap()`. The stock layer mixer and rotator call the
coherent-pool API directly rather than importing `rmem_alloc_aligned()`;
that alone does not establish that every buffer they use comes from the same
pool. The stock loader also accepts an optional `rmem=` parameter. Support for
the parameter is not proof that the bootloader supplied it.

The V1.1.0.15 `jzfb_mmap()` clears the PTE cache-attribute field to **CCA 0**
(cacheable write-through). The Ingenic manual's
[TLB-entry table](https://www.manualslib.com/manual/2646351/Ingenic-Xburst-2-Cpu-Core.html?page=71)
and [cache-attribute table](https://www.manualslib.com/manual/2646351/Ingenic-Xburst-2-Cpu-Core.html?page=75)
disagree on write allocation for that encoding, so the binary establishes
the encoding, not the allocation policy. The stock display path also calls
`dma_cache_sync()`; the mapping alone is not its whole coherency contract.

Fre3nder declares [256 MiB at address zero](../../patches/kernel/0005-x2000-board.patch#L7827)
and does not recreate the stock multimedia pool. Its
[XBurst2 cache-attribute definition](../../patches/kernel/0001-x2000-platform.patch#L1153)
keeps **CCA 1** (uncached, write-accelerated) for the active framebuffer
userspace mapping. Direct
display RDMA uses DMA addresses for its buffers; compositor/DMMU mappings
are separate and do not imply a shared fixed physical arena. No requirement
for this particular 48 MiB range has been established for the selected
Fre3nder display, USB, or eMMC paths.

Two **Fre3nder corrections to the SDK-derived path** are integrated (introduced
in `0ab88198ccbfe9f4d044df1e1330abe6b17e0dd1`, consolidated in `5cab105`):

- [RDMA and composer descriptors](../../patches/kernel/0001-x2000-platform.patch#L55469)
  use `dmam_alloc_coherent()` and its returned DMA addresses, with the existing
  descriptor alignment and publication ordering retained. The previous
  allocator used a KSEG1 alias as the operand of a non-index cache operation.
  Ingenic [documents that operand as undefined](https://www.manualslib.com/manual/2646351/Ingenic-Xburst-2-Cpu-Core.html?page=78).
  The [Linux DMA contract](https://docs.kernel.org/core-api/dma-api-howto.html#types-of-dma-mappings)
  separates CPU pointers from device addresses and coherency from ordering.
- The [optional CCA 3 path](../../patches/kernel/0005-x2000-board.patch#L6482)
  now synchronizes through the cached alias for the frame's byte size instead
  of passing the pixel count. It remains disabled in the effective
  configuration; the correction did not change the active mapping or add a pool.

## MSC/SDHCI and I/O voltage

The two stock DTBs enable non-removable **MSC0 eMMC** on **PD17–PD26**, eight
bits wide, with HS200 1.8 V signaling advertised and a 100 MHz maximum. They
disable MSC1 and MSC2 in the embedded tree and do not describe an eMMC
`vqmmc` regulator or an `ingenic,sdr` switch. This does not describe any later
stock module or bootloader reconfiguration. The
[Fre3nder board DT](../../patches/kernel/0005-x2000-board.patch#L7889)
retains the MSC0 route and separately enables **MSC1 SDIO WLAN** on **PD08–PD13**,
with a 3.3 V `vmmc` supply and its own enable/clock sequence. Neither controller
is **MSC2 on PE00–PE05**. The [X2000/E/H datasheet, §2.2.4](https://www.lumissil.com/assets/pdf/core/X2000_E_H_DS.pdf#page=20)
places both Port D buses on the 1.8 V `VDDIO` domain; [§2.2.5](https://www.lumissil.com/assets/pdf/core/X2000_E_H_DS.pdf#page=21)
places PE00–PE05 on the separate `VDDIO33_SD` domain. The pad selector does
not switch the card supply or change the pinmux. A host OCR range, `vmmc`,
or the advertised HS200 mode is not a measurement of the signal voltage. See the
[Ingenic MSC reference](https://gitee.com/ingenic-dev/ingenic-linux-docs/blob/ingenic-master/zh-cn/X2000/X2000-halley5/kernel/eMMC_SD_SDIO_%E6%8E%A5%E5%8F%A3.md)
and [pinctrl groups](../../patches/kernel/0001-x2000-platform.patch#L68301).

The stock pinctrl node at `0x10010000` explicitly requests **Port A/CIM 3.3 V**
(`ingenic,gpa_voltage = 2`) and **Port E/MSC 1.8 V**
(`ingenic,gpe_msc_voltage = 1`). These are pad-domain selections, not measured
supply voltages. Both stock kernel payloads set `CPM_EXCLK_DS` bit 31 from
the pinctrl property (store at offset `0x454e64` in the decompressed kernel).
Both root filesystem startup sequences call `/module_driver/cywdhd.sh` to
load `cywdhd.ko`.
That script assigns PE01 to host-to-Bluetooth wake, PE02 to WLAN-to-host
wake, and PE03 to Bluetooth-to-host wake. The pads therefore have a stock
board use even with MSC2 disabled. This does not imply that Fre3nder uses
those wake lines, or that bit 31 controls eMMC or SDIO signaling on Port D.

**Integrated as one board correction:** the [KE pinctrl node](../../patches/kernel/0005-x2000-board.patch#L7872)
now requests `GPIO_VOLTAGE_1V8` for `ingenic,gpe_msc_voltage`. The existing
[pinctrl probe](../../patches/kernel/0001-x2000-platform.patch#L44453) applies
that fixed setting independently of MMC bus negotiation. The board does not
set the Port A property. The [productive build](../../build/x2000/entrypoint.sh#L890)
selects only the KE DT: it replaces the base defconfig's Halley5 selection
and verifies that it is disabled. Neither active KE host has an external
signal-voltage GPIO or uses the Port E bus. This scope check does not cover
other boards using the same driver.

### MMC voltage switching — `26872206`

[Ingenic's change](https://github.com/k1-debian/linux/commit/268722060e121a9cf4ce27ee257e935df40edc01)
adds the external callback on the 3.3 V return path, selects the requested
`ios.signal_voltage` rather than a capability flag, and skips absent optional
GPIOs. The board example is M300 Gewu v1.2 MSC2 with a switch GPIO. **Only
the [optional-GPIO guard](../../patches/kernel/0005-x2000-board.patch#L2890)
is integrated** from that commit. Previously a `NULL` descriptor passed the
error check, allowing an eMMC HS200 request to write the Port E selector
even though no external switch was driven. The early return is paired with
the explicit KE pinctrl setting so that it does not leave the selector at an
unknown inherited value. The generic SDHCI core, eMMC mode negotiation and
WLAN driver are unchanged; real GPIO acquisition errors still fail probe.
The M300 return-to-3.3 V sequence is not imported.

**Hardware qualification is pending.** Offline patch replay and a textual DTS
check verified that the two changes are isolated. On the KE, verify the Port E
selector, eMMC 8-bit HS200 negotiation and tuning, and four-bit SDIO High Speed
and WLAN connectivity after cold start and on the supported resume path.

### SD/CIM pad selection — `219ee1ee`

[Ingenic's change](https://github.com/k1-debian/linux/commit/219ee1eec55f20ed04b4e9ef4cece51b392d3d0a)
moves pad selection into pinctrl helpers and board properties. On X2000 they
control `CPM_EXCLK_DS` (physical `0x100000e0`), bits 30 (CIM) and 31 (MSC);
X2500 uses a different CIM register and skips this SD selector. On Halley5 v3.0
it sets A to 1.8 V and E to 3.3 V, the reverse of the examined KE DT choices.
**Hardware mechanism already present, refactor not integrated.** Central
ownership could help a board with a physical switch. The fixed KE setting
uses the existing property and the stock KE value, not the Halley5 defaults
or the later voltage helper interface.

### Generic I/O defaults — `cc374aa2`

[Ingenic's change](https://github.com/k1-debian/linux/commit/cc374aa27b1f77a08d948138194861e3a144dd95)
adds generic 3.3 V settings for SD/DVP on X2000 and related SoCs (X2500 gets
the A property only). The later `219ee1ee` removes the SoC defaults and
specifies board values, with a 3.3 V fallback in the helper. **Do not copy the
default to KE:** its stock Port E property says 1.8 V; the matching Port A
setting is not proof that forcing both banks is appropriate. The KE has no
demonstrated need for these generic defaults.

### Voltage helper symbol dependencies — `9c82ae50`

[Ingenic's change](https://github.com/k1-debian/linux/commit/9c82ae50186579138e957346123d231f661dc753)
exports both voltage helpers with `EXPORT_SYMBOL_GPL` for callers in other
modules. This is a linkage fix, not a new hardware setting. **Not applicable
by itself:** the helper interface is not present in the productive KE tree.
Reassess the exports only if a later implementation has a cross-module caller.

The independently implemented [MSC clock-register correction](x2000-kernel-fix-integration-2026-11.md#msc-clock-register)
is already integrated; it selects the register for the correct host at
identification speed. It is not part of the vendor voltage sequence.

## TLB and RiXi

Fre3nder recognizes both XBurst2 implementation IDs and models X2000's two
Linux CPUs as SMT siblings on one physical core. The manual describes the
32-entry VTLB, 256-entry FTLB and separate first-level instruction and data
structures. It does not establish how the siblings may replace one another's
entries. See the [Ingenic SMT description](https://www.manualslib.com/manual/2646351/Ingenic-Xburst-2-Cpu-Core.html?page=7)
and [TLB hierarchy](https://www.manualslib.com/manual/2646351/Ingenic-Xburst-2-Cpu-Core.html?page=69).
The SDK's [XBurst2 TLB write sequence](../../patches/kernel/0001-x2000-platform.patch#L1783)
and its [full-invalidation path](../../patches/kernel/0001-x2000-platform.patch#L1751)
are retained. Neither is the probe-race correction below.

[`b8040d22e088c4256206d2c4d5797d5de24349f7`](https://github.com/k1-debian/linux/commit/b8040d22e088c4256206d2c4d5797d5de24349f7)
combines two independent changes:

- **TLB probe race — deferred.** The vendor build unconditionally emits the
  existing probe-miss guard for XBurst2. In Fre3nder's R4000-style Load,
  Store and Modify handlers the [common guard](https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/tree/arch/mips/mm/tlbex.c?id=c75c928bb4af01748aa107d9fb254e7ac79c49a9#n1970)
  checks `Index.P` after `TLBP`,
  only if `cpu_has_htw` or `cpu_has_shared_ftlb_ram` is true. X2000's
  [Config3.PW is documented as zero](https://www.manualslib.com/manual/2646351/Ingenic-Xburst-2-Cpu-Core.html?page=20);
  the generic shared-FTLB feature requires MIPSr6, so is false in the R5 build
  regardless of physical sharing. The guard can prevent an indexed update
  after a missed probe. It does not protect the subsequent `TLBR` from a
  replacement after a successful probe. The commit suppresses the warning
  for that latter path in the normal Load handler but does not fix it.
  X2000 implements RI/XI, but its [PageGrain table](https://www.manualslib.com/manual/2646351/Ingenic-Xburst-2-Cpu-Core.html?page=37)
  lists `IEC` as read-only zero: the legacy `TLBL` fallback is expected unless
  a CPU readback demonstrates that dedicated RI/XI exception codes can be
  enabled. Retain the warning. A CPU-scoped guard should be considered only
  after checking the generated handlers, CP0 features and the actual
  probe-miss behavior with one and two SMT threads. Neither the commit nor
  the inspected material identifies an applicable silicon erratum or supplies
  the named `rixitest` implementation.
- **Native MIPS32 ELF personality reset — integrated and runtime-qualified.**
  Before the correction, ordinary native 32-bit ELF exec could retain a
  previously set `READ_IMPLIES_EXEC` bit. Fre3nder adopts only the one-line
  personality reset from `b8040d22`, preserving the stricter generic ELF
  policy. The 64-bit implementation already contains the reset.
  Replaying the five productive patches confirms exactly one additional
  line in `arch/mips/include/asm/elf.h`.

  **Hardware qualification: PASS (2026-12-19, kernel built from `bed16a8`).**
  An unprivileged native ELF32 MIPS executable with a non-executable
  `PT_GNU_STACK` explicitly set `READ_IMPLIES_EXEC` (`0x00400000`).
  The positive control produced an `r-xp` mapping from `PROT_READ`.
  After native `exec`, the personality was `0x00000000`, a `PROT_READ`
  mapping was `r--p`, and an explicit `PROT_READ | PROT_EXEC` mapping
  was `r-xp`. All checks passed.
  This validates personality handling and VMA permissions, not hardware
  RI/XI exception handling or TLB synchronization.

## Other reviewed Ingenic changes

### PWM enable and disable — `8cf19e27`

[Ingenic's change](https://github.com/k1-debian/linux/commit/8cf19e2711e6ca6dbe650659b48dca61b00905c8)
tests the hardware enable bit before updating a waveform, disables at zero
duty, and invokes enable after each enabled apply. Both stock releases use
`module_driver/pwm_backlight.sh` to specify PC00/PWM0 at 50 kHz and an
active-high PC22 power line. Fre3nder instead uses
[PC22 as a GPIO backlight](../../patches/kernel/0005-x2000-board.patch#L7805);
the PWM consumer in the KE DT is the PC03/PWM3 beeper, which requests nonzero
duty for tone and explicit disable for silence. **Not imported:** the
[current driver](../../patches/kernel/0005-x2000-board.patch#L4276) handles
enable transitions and polarity explicitly and does not conflate zero duty
with disable. The [Linux PWM contract](https://docs.kernel.org/driver-api/pwm.html#using-pwms)
distinguishes enabled zero duty from disabled output. A hardware-enable check
might be useful if state divergence is observed; verify the status bit and the
output behavior on the relevant consumer before adapting it.

### GPT partition sizing — `35fd7772`

[Ingenic's change](https://github.com/k1-debian/linux/commit/35fd77723d76af8c5442766da66b7dada71b8b5a)
addresses a compatibility path that clamps all-ones or oversized end LBAs but
previously used the old end in the size calculation. **Integrated with
corrections:** `cd6246f6f339ec6f3e08e52cdbeefb68c84bbcfa` uses the adjusted
value consistently, encodes it in little-endian form in memory, and rejects
inverted or invalid ranges. `37a497e77f92d378962aee51a5c66d0e6af8f1f4` bounds
by the last logical LBA and converts to 512-byte sectors only when publishing
the partition. The [current parser](../../patches/kernel/0001-x2000-platform.patch#L18655)
prevents wrapped or oversized lengths without modifying GPT data on disk.
The [stock and recovery GPTs](storage-layout.md#gpt-verification) show why
Creality's nonstandard layout matters; they do not show that the captured
entries exercise the fallback. The fallback's physical end bound is not the
GPT header's last usable LBA. No further vendor delta is needed for this fix.

### File locking — `d6d1fc6b`

[Ingenic's change](https://github.com/k1-debian/linux/commit/d6d1fc6bb432fe739d01ad8f4119f0e8d030264d)
enables `CONFIG_FILE_LOCKING` in several vendor defconfigs, including Halley5
and recovery variants. It enables standard lock services such as `flock()`
and `fcntl()` record locking, not a hardware workaround. **Already enabled
independently:** the [Fre3nder fragment](../../configs/x2000/kernel.fragment#L5)
overrides the base defconfig, and the effective configuration has
`CONFIG_FILE_LOCKING=y`. There is no missing KE functionality to recover from
this commit and no reason to port its unrelated defconfig edits.

### MIPS ELF execute policy — `cf3f5fdd`

[Ingenic's change](https://github.com/k1-debian/linux/commit/cf3f5fdd11b34449a42608cf6b3daded44d602e3)
makes readable mappings implicitly executable when the ELF does not explicitly
request a non-executable stack, or when RI/XI is unavailable. This is a legacy
application compatibility policy, not a hardware erratum. **Not integrated
and not recommended for KE:** Fre3nder retains the
[generic Linux policy](https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/tree/arch/mips/kernel/elf.c?id=c75c928bb4af01748aa107d9fb254e7ac79c49a9#n339),
which only requests the flag on non-RiXi CPUs with the default stack mode.
An explicit executable stack can be handled without making other readable
mappings executable. Only a demonstrated compatibility requirement for an
identified ELF would justify revisiting that policy. It is distinct from
clearing the inherited flag in `b8040d22`.
