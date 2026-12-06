# X2000 kernel audit fixes, December 2026

Recorded on 2026-12-06 for the development branch after Fre3nder `2026.6`.
The release tag identifies `0775966a400b44f1c054d930d0fb67a89b33d535`.
The corrections start from the same Linux `7.3.7` baseline at
`c75c928bb4af01748aa107d9fb254e7ac79c49a9`. The nine findings were confirmed
against the applied kernel tree. Each correction updates the GPL-2.0-only
platform patch and its pins in a separate commit. The Ingenic SDK provenance
is `a98c2e1f22e4263ddd4153a4eca4db4dcfd2777b`.
[Platform patch](../../patches/kernel/0001-x2000-platform.patch),
[source pins](../../configs/x2000/sources.json),
[kernel provenance](../../docs/licensing-and-provenance.md#buildroot-and-x2000-kernel-provenance).

## Confirmed findings and corrections

| Commit | Finding and correction |
| --- | --- |
| `295461e` | **PLL rate table.** `_ingenic_clk_register_pll()` searched past the five entries for a zero rate. Add a zero-rate sentinel in `clk-x2000.c` and use the number of entries before it in `clk-pll-v1.c`. The registered table retains all five rates, including 300 MHz. |
| `2b7d78a` | **MSC divider table.** The Common Clock Framework searches the table until a zero divisor. Generate the same 256 register-value/divisor pairs and reserve one zeroed entry after them. This covers the eMMC and WLAN SDIO rate selection. |
| `d47a02b` | **PLL initialization.** The PLL registration passed an uninitialized flags field to the clock core. Zero-initialize `clk_init_data` and assign the flags from the clock descriptor. |
| `312017f` | **CGU enable timeout.** The `.enable` callback discarded the timeout from `cgu_divider_enable()`. Return its result after releasing the register lock and restoring IRQ state so the clock core can unwind a failed enable. |
| `964eb6e` | **Idle IRQ return.** `ingenic_wait_irqoff()` enabled IRQs before the generic idle path exited context tracking. Leave local IRQs disabled across the callback's return. The generic idle path enables them after `ct_cpuidle_exit()`. |
| `adce5cf` | **Effective INTC affinity.** The driver programmed one bank without reporting that CPU to the IRQ core. Publish the selected CPU at legacy domain mapping, explicit affinity changes and vendor IRQ migration. The two runtime writers use the existing INTC lock. Requests without an online target return `-EINVAL` before a bank is accessed. |
| `ed2de15` | **OST CPU map bounds.** The final valid cell caused an overflow warning. Check capacity when starting each CPU/offset pair. The two pairs in the KE DTB fit and the next CPU cell is rejected before a write. |
| `4131e9e` | **INTC CPU map bounds.** Apply the same pair-boundary check to `cpu-intc-map` so a full map is accepted and a surplus CPU cell is rejected. |
| `49e17a5` | **OST MMIO errors.** `of_io_request_and_map()` returns error pointers for failed mappings. Test both results with `IS_ERR()` and propagate the original errno. A failed per-CPU mapping also unmaps and releases the global window already acquired by the probe. |

Upstream contracts checked on the pinned Linux revision include
`drivers/clk/clk-divider.c` and `drivers/clk/clk.c` for clock tables and
provider callbacks, `include/linux/cpuidle.h` and `kernel/sched/idle.c` for
idle IRQ state, `include/linux/irq.h` and `kernel/irq/manage.c` for effective
affinity, and `drivers/of/address.c` for mapping errors and resource ownership.
[Upstream Linux tree](https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/tree/?id=c75c928bb4af01748aa107d9fb254e7ac79c49a9),
[November audit](x2000-kernel-audit-2026-11.md#open-findings).

## Static validation

- At every fix, verify the five patch digests and replay the ordered series
  using `git apply --cached --check` and `git apply --cached` in an isolated
  Git index. Compare the resulting kernel diff to the previous tree and
  update the digest and result-tree pin. The final tree is
  `204a6276d651c5358af696bcb26cfc6dc72cdfab`. The final platform patch SHA-256
  is `3f0db67f60ce7bde2f32d61b5d8e7dba6f54c8d20ec76680dfda94578a90c12c`.
- Run MIPS GCC `-fsyntax-only` on the changed translation units after each
  fix using the existing release headers and recorded Kbuild flags. All six
  final units pass. The nine missing-prototype warnings also occur in the
  pre-change sources with the same flags.
- Compare the PLL tuples and MSC divider formula with the pre-change tree.
  Inspect both four-cell maps in the release DTB and check the bounds in a
  source-based model with zero through six cells for `NR_CPUS=2`.
- Review the full and staged diffs and run both Git whitespace checks before
  each commit. The worktree is clean after each correction.

The SMT topology finding and the outstanding FP and freeze hypotheses remain
outside this correction series. The December investigation records the
existing hardware observations. [Floating-point investigation](x2000-fpu-investigation-2026-12.md).

## Kernel build for hardware qualification

The smallest common validation build is the development kernel-only scope.

```sh
scripts/build-x2000 --kernel-only --develop
```

It produces `kernel.uImage`, the KE DTB, the effective configuration, a
manifest and checksums under `kernel-only/`. After separate build and hardware
authorization, qualify boot on both hardware threads, eMMC and WLAN SDIO
enumeration, and idle wakeup with OST and INTC interrupts. Kernel compilation
and hardware qualification were outside the completed static checks.
[Kernel-only artifact contract](../../docs/build.md#partial-builds-and-reuse).
