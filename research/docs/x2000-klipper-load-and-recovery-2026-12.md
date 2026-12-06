# X2000: Klipper workload reproducibility and recovery under memory pressure

- **Test date:** 2026-12-06
- **Status:** Completed short-workload comparison; completed overload/recovery observation; full-workload comparison incomplete
- **Platform:** Creality Ender-3 V3 KE, Ingenic X2000, Fre3nder development image (2026.6 series)
- **Kernel:** `7.3.7-fre3nder`
- **Related research:** `x2000-fpu-investigation-2026-12.md`, `x2000-kernel-audit-fixes-2026-12.md`

## 1. Objective

Determine whether the floating-point discrepancies previously reproduced by a synthetic stress test have an observable effect on Klipper's actual motion calculations. Assess the system's behaviour if a large application workload exhausts available resources. The second objective emerged from the full-workload attempt; it was not a predefined memory-pressure benchmark.

The synthetic FPU findings and reports of complete system freezes on NebulaOS motivated this work. This investigation is not a controlled comparison with NebulaOS and does not establish a cause for its reported freezes.

## 2. Test environment

| Component | Configuration |
| --- | --- |
| SoC | Ingenic X2000, two logical CPUs, both enabled |
| APLL / MPLL | 1200 / 1500 MHz |
| Physical RAM | 256 MiB; approximately 242 MiB reported by `free -m` |
| Swap | None |
| Host software | `v0.14.0-0-gc9559fa04-fre3nder-passive-uart-v2` |
| F005 MCU | `fre3nder-f005-2026.6-0-g09ee49e1`, GD32F303xE, 120 MHz |
| Host MCU (`rpi`) | `v0.14.0-0-gc9559fa0-fre3nder`, Linux, 50 MHz protocol clock |
| Background services | Production Klipper, host MCU, Moonraker, management daemon, Lighttpd, Fre3nderScreen, camera, app updater and OctoApp retained |
| Physical printer | Idle; no actual print in progress |
| Short-test storage | RAM-backed `/tmp` |
| Full-test storage | Temporary directory on persistent HOME filesystem |

Both MCU dictionaries were verified against the versions reported by the running Klipper instance. The production printer configuration, firmware and system settings were not changed for this test. No swap, CPU underclocking or SMT changes were introduced.

The batch configuration retained the reference printer's Cartesian kinematics, stepper and extruder parameters, velocity and acceleration limits, BLTouch configuration and calibrated input shaping. Its principal motion settings were:

| Setting | Value |
| --- | --- |
| Maximum velocity | 500 mm/s |
| Maximum acceleration | 8000 mm/s² (overridden by slicer commands where applicable) |
| Maximum Z velocity / acceleration | 30 mm/s / 300 mm/s² |
| Square corner velocity | 5 mm/s |
| Input shaper | MZV X 62.4 Hz; MZV Y 39.8 Hz |
| Rotation distance (X/Y/Z/E) | 40 / 60 / 8 / 7.53 mm |
| Microsteps | 16 on all four motors |

Hardware-specific startup and shutdown procedures, homing, bed mesh, heating commands, TMC configuration, filament recovery, accelerometer and operational macros were excluded. The isolated configuration used non-existent serial paths, omitted `x2000_passive_uart`, enabled `force_move` solely for simulated position initialisation, and directed MCU output to files. The batch files are **not printable G-code** and must not be sent to a live printer as a print job.

## 3. Workload and method

A real OrcaSlicer 2.5.3 job containing six 3DBenchy models provided the motion commands. The original job contains 240 layers, a maximum Z height of 48 mm and an estimated normal print duration of 3 h 18 min 50 s. Two simulation inputs were derived from this job, retaining slicer motion and velocity-limit commands and using a synthetic initial position.

| Input | Layers | G1 commands | `SET_VELOCITY_LIMIT` commands | Bytes |
| --- | ---: | ---: | ---: | ---: |
| Original job | 240 | 786221 | 10730 | 22005072 |
| Short batch | 3 | 18599 | 507 | 469418 |
| Full batch | 240 | 786218 | 10730 | 18871477 |

The non-comment commands in the short input, excluding its final `M400`, match the prefix of the full simulation input. The full input is approximately 42.27 times larger by G1 command count; this does not imply a linear increase in runtime or memory use.

### Batch execution

From the isolated test directory (example for the short test):

```sh
python3 -B /usr/share/klipper/klippy/klippy.py \
    batch.cfg -i benchy6.gcode -o run1.bin \
    -d f005.dict -d rpi=host.dict -l run1.log
```

The batch mode executes the actual Klipper host motion algorithms but does not send its computed commands to the physical MCUs. The normal real-time pacing and hardware feedback are not reproduced. A separate production Klipper instance remains running. The batch execution is therefore an application-derived computational stress workload, not an end-to-end simulation of printing.

For the short comparison, MCU output frames were validated and decoded with Klipper's own `msgproto.py` and the matching F005 dictionary. The ordered sequence of `queue_step`, `set_next_step_dir` and `reset_step_clock` commands was compared independently for each motor, together with its `config_stepper` command. The per-motor comparison excludes packet framing, packet ordering between motors and unrelated commands. It retains step counts, direction changes, intervals, interval increments and clock-reset values. SHA-256 digests of the decoded motor commands complement the direct sequence comparisons.

## 4. Short workload: motion reproducibility

Five independent batch runs completed successfully.

| Run | Wall time (s) | Reported print time (s) | Valid F005 packets | Exit |
| ---: | ---: | ---: | ---: | --- |
| 1 | 17.50 | 512.091 | 31429 | 0 |
| 2 | 16.53 | 512.091 | 31424 | 0 |
| 3 | 16.54 | 512.091 | 31409 | 0 |
| 4 | 16.56 | 512.091 | 31431 | 0 |
| 5 | 16.44 | 512.091 | 31424 | 0 |

Mean wall time: 16.714 s. Mean reported print-time to wall-time ratio: 30.64. This ratio describes batch computation throughput for this workload only, not a measured real-time CPU utilisation or guaranteed performance margin.

The F005 raw binary hashes differed between runs, and the Host MCU raw output differed in run 4. F005 packet counts varied. Nevertheless, all five runs produced identical motor-specific command sequences for all four motors.

| Motor | OID | Step pin | Commands per run | Step count per run | Matches reference |
| --- | ---: | --- | ---: | ---: | --- |
| X | 4 | PC2 | 82256 | 1001669 | 5/5 |
| Y | 7 | PB8 | 75693 | 1116938 | 5/5 |
| Z | 8 | PB6 | 4505 | 28920 | 5/5 |
| Extruder | 9 | PB4 | 60081 | 399076 | 5/5 |
| **Total** | | | **222535** | **2546603** | |

Across five runs: 1112675 motor commands and 12733015 steps (sum of `queue_step count` fields, not independent FPU trials or physical step measurements).

Common decoded per-motor SHA-256 digests:

```text
X e41087b878e842518e8f7ba7ad444a4e8c9f5a3455280d3d151f72b5397183db
Y c347460378c93ee2d0f0696789ad30c6e9fc99fc0f376ff97829263b5f546655
Z 0663df477106cbf5663384e8ad2bdf25c82c6e4ad05ab827c6d436955107ce1a
E 09845cde4cd1d942c8834b1cf36e82556919f92ab392163ad70f130db0d32725
```

**Result: PASS — motion-command reproducibility for the tested short workload.** No run-to-run motion differences or system freezes were observed. This is a relative comparison against run 1; an independent mathematical or hardware reference was not used. The result does not establish the absence of all FPU errors, nor does it validate every MCU command or actual mechanical motion.

## 5. Full workload: memory exhaustion

The full 240-layer input was processed using the same unpaced batch mode, with its input and output stored on persistent HOME to avoid holding large files in tmpfs. Three sequential runs were planned; the first was terminated by the kernel, and the loop stopped. Runs 2 and 3 were not executed. No complete full-workload result or motion comparison is available.

Recorded terminal output:

```text
=== FULL BENCHY RUN 1 ===
Command terminated by signal 9
real    1h 0m 28s
user    6m 38.49s
sys     8m 21.68s
```

During the overload, the display did not respond and new SSH connections timed out during banner exchange. ICMP remained responsive at the time of the check: four packets received, zero loss, average RTT 1.558 ms. The host recovered without an operating-system restart.

The kernel log identifies a global out-of-memory event:

```text
[ 9036.231279] python3 invoked oom-killer: ...
[ 9041.265881] oom-kill:constraint=CONSTRAINT_NONE,nodemask=(null),task=python3,pid=2156,uid=0
[ 9041.357491] Out of memory: Killed process 2156 (python3) total-vm:176384kB, anon-rss:101048kB, file-rss:1444kB, shmem-rss:0kB, UID:0 pgtables:168kB oom_score_adj:0
```

The invoking Python process was PID 656 (management daemon); the selected victim was PID 2156 (the additional batch instance). The batch victim had about 100.1 MiB resident memory (98.7 MiB anonymous and 1.4 MiB file-backed), and about 172.3 MiB virtual address space. The latter is not physical memory consumption. At the OOM snapshot, global anonymous active/inactive memory amounted to approximately 195 MiB, and the Normal zone had approximately 4 MiB free. No swap was available.

After the OOM intervention:

```text
15:43:29 up 2:31, load average: 7.55, 13.37, 12.60
Mem: 242 total, 116 used, 85 free, 10 shared, 41 buff/cache, 105 available (MiB)
Swap: 0
```

The 1/5/15-minute load averages are consistent with sustained overload, not direct CPU utilisation measurements. High kernel CPU time, the OOM memory snapshot and the prolonged unresponsiveness are consistent with severe memory pressure and reclaim. The exact contributions of reclaim, storage I/O, scheduling delays and internal Klipper queues were not measured. In particular, a memory leak or a specific queue-growth defect has not been established.

## 6. Production Klipper safety shutdown and recovery

The production Klipper process remained alive (PID 791), but communication with the F005 MCU timed out during the recovery phase. The printer entered Klipper's shutdown state. This is a real operational impact of the artificially induced resource exhaustion, not a successful full print simulation.

Approximate event sequence, using kernel uptime timestamps and Klipper monotonic timestamps from the same boot:

| Timestamp (s) | Observation |
| ---: | --- |
| 9036.231 | OOM killer invoked |
| 9041.357 | Batch process PID 2156 killed |
| 9044.064 | Production Klipper API request recorded |
| 9049.748 | F005 communication timeout and Klipper shutdown |
| 9496.814 onward | Clock-estimation recovery visible for both MCUs |

The shutdown was logged approximately 8.39 s after the OOM victim was killed. This is the time of detection/logging, not necessarily the start of the communication disruption.

```text
Timeout with MCU 'mcu' (eventtime=9049.747538)
Transition to shutdown state: Lost communication with MCU 'mcu'
MCU 'rpi' shutdown: Command request
```

The serial statistics at shutdown reported zero retransmitted bytes and zero invalid bytes for both MCUs. The severe clock-estimation deviations followed by convergence on both MCU clocks are consistent with host-side timing disruption; these observations do not prove an independent UART fault or exclude every hardware/transport issue. No FPU-related causal mechanism was established.

The printer subsequently reported `state: ready` and `state_message: Printer is ready` after the recovery procedure, with the same production Klipper PID 791. An operating-system restart was not needed. This was controlled recovery, not automatic resumption of printing. Because the physical printer was idle, heater and motor safety behaviour under an active print was not directly verified.

## 7. Outcome classification

| Criterion | Result |
| --- | --- |
| Short-workload motion reproducibility | PASS — identical decoded motor commands across all five runs |
| Full-workload completion / reproducibility | INCOMPLETE — OOM termination on first attempt |
| Kernel survival under extreme memory pressure | PASS — no kernel panic or irreversible full-system freeze observed |
| OOM intervention | PASS — additional test process selected and killed |
| Production processes preserved | PASS — observed production services remained present |
| Continuous userspace responsiveness | DEGRADED — SSH and display temporarily unavailable |
| Production MCU communication continuity | FAIL — communication timeout |
| Klipper protective shutdown | PASS — shutdown state recorded |
| OS recovery without reboot | PASS — services became reachable again |
| Printer readiness after controlled recovery | PASS — API returned `ready` |

**Overall:** the unplanned extreme-memory-pressure event is a successful observation of system survival and controlled recovery, not a successful uninterrupted printing or availability test. The expected resource-exhaustion and application protection mechanisms operated. No unrecoverable crash comparable to the reported NebulaOS freezes was reproduced in this investigation.

## 8. Conclusions and disposition

The synthetic floating-point errors remain reproducible, but their effect on the tested Klipper motion-command workload was not observable. The short application workload provides useful reproducibility evidence. The full batch attempt demonstrates the system's resource limits and recovery behaviour rather than the correctness of a complete print job.

No causal relationship between FPU discrepancies and the OOM-induced communication loss or reported NebulaOS freezes has been demonstrated. Differences in system design or kernel implementation may matter but were not isolated by these tests.

No production change is proposed as a result of this experiment: retain 1200 MHz APLL, both hardware threads, the current FPU implementation and independently justified kernel fixes. Do not mask MCU timeouts, add swap, introduce new monitoring services or apply speculative fixes solely to accommodate this artificial workload. Reopen the investigation if comparable resource exhaustion, timing failures or motion discrepancies become observable in normal operation.

If a full application-level simulation is required later, use a separately controlled, paced and memory-bounded test with a fail-fast memory threshold and continuous telemetry; do not repeat the unbounded full batch against live production services without safeguards.

## 9. Evidence and reproducibility notes

Evidence consists of the captured terminal output from the five short runs, the decoded motor comparison, the full batch termination output, the kernel OOM dump, Klipper shutdown and clock-estimation logs, and the final `/printer/info` response. The temporary test directory names were held in `SIMDIR`, `REMOTE_SIMDIR` and `REMOTE_FULLDIR`; local results included `reproducibility.log`, `motion-comparison.log`, `full/run1-result.log` and `/tmp/fre3nder-oom-klippy.log`. Their continued presence on the original test host has not been verified. No complete raw full-run output has been claimed or archived here.

Input fingerprints independently calculated from the supplied files:

```text
417133262886dc0346a99e85e2220572f23c4eab029f18d6577eb7aab7fe7cf6  3DBenchy_PLA_3h19m.gcode
4ffc73b5e9bb596dca042c474d10e4363904fe0410dacf70752aa3eb9d200717  fre3nder-benchy6-simulation-first3layers-20261206.gcode
569a5acd1c6b611df2cd72dcd5da2ae290cd40546fe6b79191ac8f9cc27d8517  fre3nder-benchy6-simulation-full-20261206.gcode
7c0a84265f7b84974850d139a394d25e077b0cc0d39b6a7d73bf405b121a3484  fre3nder-motion-compare-20261206.py
```

The last file is the streaming comparison script prepared for the full workload; it was not used to produce the completed five-run short comparison and has not been validated against completed full-run output. This report records the observations, not a new experiment or a change to the released firmware.
