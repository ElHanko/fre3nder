# X2000 / XBurst-II floating-point stress investigation, December 2026

Recorded on 2026-12-06. **Status: research paused; no production change.**

## Scope and motivation

NebulaOS reported complete host freezes during printing and floating-point
result mismatches under synthetic concurrent load. Fre3nder reproduced the
floating-point mismatches on its reference Ender-3 V3 KE to assess whether
this is specific to NebulaOS or a wider platform limitation. The purpose was
hardware research, not qualification of a workaround or diagnosis of a
confirmed Fre3nder printing defect.

## Test setup

The operator's test record identifies the following runtime:

- Ingenic X2000 (XBurst II), two logical CPUs, 256 MiB RAM.
- Linux `7.3.7-fre3nder`, SMP PREEMPT, without PREEMPT_RT.
- Buildroot 2025.02.20 LTS and Klipper v0.14.0.
- APLL 1200 MHz and MPLL 1500 MHz, unchanged for all runs.
- Klipper, Moonraker, Fluidd service and camera available; camera at 720p/15 FPS.
- No active print in any of the three runs.

The original [NebulaOS fptest.c, pinned source][fptest] was compiled using
Fre3nder's existing MIPS cross-toolchain. The recorded compiler/linker flags
were:

```text
-Os -ffp-contract=off -fno-math-errno
-s -pthread -no-pie
-fno-asynchronous-unwind-tables
-Wl,-z,noexecstack -Wl,-z,max-page-size=4096 -lm
```

The ELF reported MIPS32r2, 32-bit GPR and CPR1 sizes, no additional ISA
extensions or ASEs, and `Hard float (32-bit CPU, Any FPU)`. The actual runtime
FR mode was not independently established by this ABI report.

A round performs 4000 dependent double-precision calculation steps and
compares the final results bit-for-bit with the reference. The mixed test
used a CPU0-pinned shell busy loop and the FP worker on CPU1. The shell's
affinity was set using Python `os.sched_setaffinity()` and verified using
`/proc/PID/status`. This integer workload is not a comprehensive execution-unit
or electrical stress test. The single-worker run left normal services active
on the other CPU; it did not establish exclusive use of the FPU.

## Observed results

Each test lasted 600 seconds. Counts are rounds, not individual arithmetic
instructions or independently distributed failures. Rates below are
recalculated from the recorded counts.

| Test | CPU0 | CPU1 | Rounds | Failed rounds | Failures / 100,000 rounds |
| --- | --- | --- | ---: | ---: | ---: |
| Dual FP | FP stress | FP stress | 713,296 | 4,247 | 595.405 |
| Single FP | Normal services | FP stress | 457,951 | 4 | 0.873 |
| Mixed | Integer busy loop | FP stress | 443,140 | 2 | 0.451 |

Dual-FP breakdown:

| CPU | Rounds | Failed rounds |
| --- | ---: | ---: |
| CPU0 | 356,778 | 2,329 |
| CPU1 | 356,516 | 1,918 |

The original per-CPU record lists 356,516 rounds for CPU1 (356,778 + 356,516
= 713,294). The reported aggregate is 713,296. The two-round discrepancy is
unresolved; the aggregate is used for the normalized comparisons above.

The reference bit patterns were identical across all three runs:

```text
3ff9e4a196bee75d
404cadd8f972b8f7
c0721a8ea3c96008
400a0a2387bd4660
3fea603be79c3f5a
40772dead1106be2
3ff8fe1b20e5e28e
401713227b44e29f
```

Dual-FP mismatches frequently affected v0, v2, v3, v5 and v6 together. The
single-FP and mixed runs included isolated v4 deviations of a few ULP.
These observations do not establish which original instruction failed or
bound the error magnitude for every failed round.

No complete system freeze occurred in any of the three stress runs. The
normalized dual-FP mismatch rate was approximately 1319 times the mixed-load
rate. The low counts in the single-FP and mixed runs do not establish a
meaningful difference between those two workloads.

This record preserves the operator-provided measurements and test parameters.
The original per-run logs and executable hashes were not available for
inclusion or independent verification here. No raw third-party source is
redistributed by this record.

## External comparison

NebulaOS reported the following 600-second synthetic test results:

| CPU clock | Rounds | Failed rounds |
| ---: | ---: | ---: |
| 1200 MHz | 626,603 | 2,302 |
| 1008 MHz | 519,484 | 174 |
| 960 MHz | 482,619 | 10 |
| 912 MHz | 450,358 | 0 |

The lower observed mismatch counts at lower clock frequencies are consistent
with a timing-sensitive mechanism, but do not identify its cause. A zero
count in one finite stress run is not proof of error-free operation.
NebulaOS also reported a print-time host freeze at 912 MHz. Thus the available
results do not establish a causal connection between arithmetic mismatches
and complete host freezes.

As of 2026-12-06, [NebulaOS issue #41][issue] includes freeze reports without
USB traffic and with an additional power supply. A suspected association
with its memory-monitoring service was not supported by a wider review of
recorded freezes. The project is testing stock-style SMP synchronization;
a [freeze report on test build 2][test2-freeze] shows that this candidate has
not eliminated the reported symptom in all tested circumstances. None of
these observations identifies a universal cause or rules out every power,
USB or synchronization-related mechanism.

## Interpretation and limitations

The strong association with simultaneous FP workloads, rather than the
particular mixed integer/FP workload, warrants investigation of FP-specific
execution and shared-resource interactions. Candidate mechanisms include
pipeline timing, resource arbitration, register state or context handling,
clock gating and electrical behavior under FP-heavy load. A silicon erratum
and a shared low-level software defect remain possible; neither is proven.
The [X2000/E data sheet][datasheet] and [XBurst-II programming manual][manual]
provide architectural context, not confirmation of this particular defect.
No specific public erratum was identified in the limited investigation.

The platform patch includes MIPS register-layout, MXU context, exception and
idle-path changes. These are potential review areas, not demonstrated causes;
see the [platform patch][platform] and the existing [kernel audit](x2000-kernel-audit-2026-11.md).

The synthetic stress workload does not establish a representative printing
failure rate. Klipper is the principal compute-intensive workload during
normal printing, but its C helper threads may execute floating-point work
concurrently. The number of services or processes alone is not a measure of
FP concurrency, memory pressure or kernel contention.

A workload-dependent interaction is plausible: stock firmware may avoid
triggering the condition through its normal workload or platform-specific
implementation, while an alternative stack may expose it through different
scheduling, synchronization or concurrent services. It is not established
that Creality knew about the mismatches, that NebulaOS introduces excessive
parallelism, or that its architecture causes the reported freezes. No
controlled stock/Fre3nder/NebulaOS workload comparison or multi-device
qualification was performed in this investigation.

No recurring print-time freeze pattern comparable to the current NebulaOS
reports, and no print-quality or motion-control defect attributable to these
FP mismatches, has been established on the Fre3nder reference system. This
is not a claim that Fre3nder has never frozen or that silent arithmetic
corruption cannot affect a print. The existing November kernel audit records
separate freeze-related investigations.

## Disposition and reopening criteria

Keep this result in research. Retain the current production CPU clock, SMP
configuration and kernel; do not introduce a clock cap, CPU affinity policy,
FPU workaround, or imported NebulaOS patch solely on these findings. No
change to the Fre3nder 2026.6 release is justified by this record alone.

Further instruction-specific tests (`add`, `sub`, `mul`, `div`, `sqrt`, each
in single and double precision), FR-mode comparisons and context-switch
experiments are deferred. They are proposed investigations, not completed
hardware tests. Reopen this work if a reproducible relevant Fre3nder printing
defect or recurring freeze pattern emerges, or if new credible external
evidence materially changes the risk assessment. Prefer representative
workload measurements and reproducible offline motion-data comparisons
before a broad microbenchmark or kernel-change campaign. Any eventual
hardware stress test must run outside an active print.

[fptest]: https://github.com/NebulaOS-KE/NebulaOS-firmware/blob/00e4f16f35817d1098fb895d4a37f54191e31e49/tools/hwcap/fptest.c
[issue]: https://github.com/NebulaOS-KE/NebulaOS/issues/41
[test2-freeze]: https://github.com/NebulaOS-KE/NebulaOS/issues/41#issuecomment-7448301794
[datasheet]: https://atta.szlcsc.com/upload/public/pdf/source/20210222/C2689397_1D7FCFE20889D15258BC53B5C4EC9B0C.pdf
[manual]: https://www.manualslib.com/manual/2646351/Ingenic-Xburst-2-Cpu-Core.html
[platform]: ../../patches/kernel/0001-x2000-platform.patch
