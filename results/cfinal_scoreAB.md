# C-final score (S=2, tile 2^24, D=2, lambdas ['0.15', '0.21', '0.28'])

## P7 correctness
- processes parsed: 69; failing: 0; preflight negative test detected: True
- real-circuit proofs: run `zkreal assemble` on real_*_off.txt / real_*_on*.txt (scored separately)
- **P7 HOLDS** (any invalid process is excluded from all other analyses)

## Online, main analysis (all valid processes)
| workload | λ | seeds | mean-latency reduction static→TierZK, median (range) % | P1 seeds | P2 seeds (p90) | P3 seeds (thru) | P4 |
|---|---|---|---|---|---|---|---|
| rnd | 0.15 | 5 | 24.4 (21.1..25.9) | 5/5 | 5/5 | 5/5 | single thru 0.140, single>static 5/5 |
| rnd | 0.21 | 5 | 23.1 (22.1..28.8) | 5/5 | 5/5 | 5/5 | single thru 0.168, single>static 5/5 |
| rnd | 0.28 | 5 | 21.6 (19.7..29.2) | 5/5 | 5/5 | 5/5 | single thru 0.170, single>static 5/5 |
| sha | 0.15 | 5 | 23.4 (21.4..26.3) | 5/5 | 5/5 | 5/5 | single thru 0.141, single>static 5/5 |
| sha | 0.21 | 5 | 26.0 (22.6..27.6) | 5/5 | 5/5 | 5/5 | single thru 0.171, single>static 5/5 |
| sha | 0.28 | 5 | 22.2 (20.7..27.6) | 5/5 | 5/5 | 5/5 | single thru 0.173, single>static 5/5 |
| pos | 0.15 | 5 | 17.1 (15.6..19.4) | 5/5 | 5/5 | 5/5 | single thru 0.140, single>static 5/5 |
| pos | 0.21 | 5 | 17.2 (14.8..19.5) | 5/5 | 5/5 | 5/5 | single thru 0.166, single>static 5/5 |
| pos | 0.28 | 5 | 13.7 (11.2..21.4) | 5/5 | 5/5 | 5/5 | single thru 0.168, single>static 5/5 |
- P1 HOLDS; P2 HOLDS (rows with λ index ≥1); P3 HOLDS; P4 HOLDS

## Online, sensitivity (exclusive at start and no other job at end)
| workload | λ | seeds | mean-latency reduction static→TierZK, median (range) % | P1 seeds | P2 seeds (p90) | P3 seeds (thru) | P4 |
|---|---|---|---|---|---|---|---|
| rnd | 0.15 | 5 | 24.4 (21.1..25.9) | 5/5 | 5/5 | 5/5 | single thru 0.140, single>static 5/5 |
| rnd | 0.21 | 5 | 23.1 (22.1..28.8) | 5/5 | 5/5 | 5/5 | single thru 0.168, single>static 5/5 |
| rnd | 0.28 | 5 | 21.6 (19.7..29.2) | 5/5 | 5/5 | 5/5 | single thru 0.170, single>static 5/5 |
| sha | 0.15 | 5 | 23.4 (21.4..26.3) | 5/5 | 5/5 | 5/5 | single thru 0.141, single>static 5/5 |
| sha | 0.21 | 5 | 26.0 (22.6..27.6) | 5/5 | 5/5 | 5/5 | single thru 0.171, single>static 5/5 |
| sha | 0.28 | 5 | 22.2 (20.7..27.6) | 5/5 | 5/5 | 5/5 | single thru 0.173, single>static 5/5 |
| pos | 0.15 | 5 | 17.1 (15.6..19.4) | 5/5 | 5/5 | 5/5 | single thru 0.140, single>static 5/5 |
| pos | 0.21 | 5 | 17.2 (14.8..19.5) | 5/5 | 5/5 | 5/5 | single thru 0.166, single>static 5/5 |
| pos | 0.28 | 5 | 13.7 (11.2..21.4) | 5/5 | 5/5 | 5/5 | single thru 0.168, single>static 5/5 |
- P1 HOLDS; P2 HOLDS (rows with λ index ≥1); P3 HOLDS; P4 HOLDS

## P5 offline 2^26: TierZK vs bellperson-style (q = per_proof_med_ms ratio; check = ratio of ratio_to_native_med)
- rnd: q=0.949 (pred q=0.943), check=0.952; TierZK 3074 ms vs 3240 ms
- sha: q=0.962, check=0.961; TierZK 2993 ms vs 3111 ms
- pos: q=1.006, check=1.009; TierZK 3613 ms vs 3593 ms
- **P5 HOLDS**

## P6 model accuracy (rnd)
- online: n=30/30, median |err| 0.8% (≤10%), max 2.6% (≤25%)
- offline Pareto: n=12/12, median |err| 0.3% (≤5%), max 1.2%
- **P6 HOLDS** (missing cells count as failure)

## P8 memory
- chosen S=2: online-phase NVML peaks [21966, 21966] MiB (limit 24576)
- whole-process NVML peaks over 69 timed processes: max 31790 MiB (disclosed: reference build exceeds 24 GiB briefly)
- **P8 HOLDS**

## Measurement conditions
- valid timed processes: 69; exclusive at start and alone at end: 69
