Status: REGISTERED 2026-11-01 (approved by the author before submission)

# C-final: predictions and falsification rules (registered before the run)
Every prediction is scored ONLY on C-final data. C1–C3 and C4-pre are pilot data.

## Basis
- **Model:** model v2 (`tierzk_model2.py`), calibrated only from the per-tile traces of C4-pre job 157.
  - Calibration runs: 2^26, synthetic rnd witness (rho 20%), B = 3, tiles 2^24–2^26, D = 2/3, G2 in the ring.
  - Per-call MSM time = measured median per (key component, tile size); predictions are made only at calibrated tile sizes.
  - md5 of calib.json and of the model are in `predictions_numeric.txt`.
- **In-sample fit:** offline, all 5 calibration configurations within ±0.5%.
- **Check against job 156** (vram26: λ = 0.3 normalized, 12 arrivals, seed 3):
  - Carousel 25:2 and 25:3: +1.2% and +1.3%. These are held out: they were never used to change the model.
  - Warm static 25:2: −8.9% with the first version (`tierzk_model2_before_static_fix.py`); +2.7% with the frozen model. In between, the static policy was corrected to the v13 code: the pass starts only after POLY and `pf.join()` of the D-tile prefetch. This point therefore does not count as held out.
- **Workloads:** the model is calibrated for rnd only. For sha and pos, only directional predictions are made.

## Fixed design (see params.env and cfinal_job.sh)
- **S:** fixed by the vram stage.
  - Rule: S = 3 iff, with the S = 3 configuration, both online policies have an NVML per-process peak during the online phase (after the reference context is freed) below 24 GiB, and per-process memory is reported. Otherwise S = 2, including when the measurement fails or S_FINAL is missing.
  - Expected: borderline. In C4-pre, the binary's own device-memory counter read 24 990–26 078 MiB on offline B = 3 processes, including the reference context and extra tile contexts. That is not an NVML per-process value.
- **Shared configuration:** highest static-batch throughput (smallest predicted offline ms/proof at B = S); ties within 1% go to the configuration with less pinned memory.
  - S = 3 → tile 2^25, D = 3.
  - S = 2 → tile 2^24, D = 2.
- **Loads:** ρ = 45 / 65 / 85% of the model capacity of that configuration.
  - S = 3: λ = 0.20, 0.29, 0.37 per second.
  - S = 2: λ = 0.15, 0.21, 0.28 per second.
  - Arrivals: Poisson, normalized so the realized rate equals λ (TZ_NORM); 50 per run; 5 seeds (101, 103, 107, 109, 113).
- **Policies,** all on identical arrival sequences in one process per seed:
  - Single-proof (static, B = 1, warm).
  - Static batch (B = S, warm prefetch of D tiles).
  - TierZK carousel (S slots).
  - Order per seed index: (1,2,3), (3,2,1), (2,3,1), (3,1,2), (1,3,2), where 1 = single, 2 = static, 3 = TierZK.
- **Metrics:** from the `tierzk_online` line: mean_s, p90_s, thru_per_s (= 50 / time of the last completion; under TZ_NORM, thru_per_s ≤ λ always) and msm_mismatch.

## Predictions
"Cell" = (workload, load, seed); n = 5 seeds per (workload, load).

**P1 (main claim, all 3 workloads).**
- TierZK mean_s < static mean_s in ≥ 4 of 5 seeds, at every load.
- Model, rnd, median reduction (range):
  - S = 3: 33.5% (28.9–34.5), 36.3% (33.8–37.9), 39.1% (37.2–42.5).
  - S = 2: 25.0% (21.8–26.0), 24.5% (22.2–27.5), 22.2% (20.0–29.9).
- **Falsified if:** for any workload and load, fewer than 4 seeds favour TierZK; or the median paired reduction at the middle load is below 10% for any workload.

**P2 (tail, all workloads, middle and high load).**
- TierZK p90_s < static p90_s in ≥ 4 of 5 seeds.
- **Falsified if** fewer than 4 seeds favour TierZK at any of these 6 (workload, load) pairs.

**P3 (no throughput cost, all workloads and loads).**
- thru_per_s(TierZK) ≥ 0.95 × thru_per_s(static) in ≥ 4 of 5 seeds.
- **Falsified if** this fails for any (workload, load).

**P4 (single-proof, all workloads).**
- (a) At every load with λ ≥ 0.19 (all S = 3 loads; S = 2 loads L1, L2), the median over seeds of single-proof thru_per_s < 0.95 λ (saturated). The model gives at most 0.171/s.
- (b) At every load, single-proof mean_s > static mean_s in every seed. At S = 2 L0 the model has single-proof stable: 12.00–16.23 s vs 8.05–8.48 s.
- **Falsified if** (a) fails for any (workload, load) concerned, or (b) fails in any cell.
- Single-proof is never used for model scoring.

**P5 (offline, 2^26, all workloads).**
- Metric: ratio q = per_proof_med_ms(TierZK, stream:T:D:bS) / per_proof_med_ms(bellperson-style, stream:26:2:bS). The two run in different processes; each process also reports native, and the ratio of their ratio_to_native_med is given as a check.
- Prediction (rnd): q = 0.966 (S = 3: 2272 vs 2351 ms), q = 0.943 (S = 2: 3080 vs 3266 ms).
- Pinned ring memory, analytic, D × tile bytes:
  - S = 3: 3 × 3 GiB = 9 GiB vs 2 × 6 GiB = 12 GiB.
  - S = 2: 2 × 1.5 GiB = 3 GiB vs 12 GiB.
- **Falsified if** q > 1.05 for any workload, i.e. TierZK more than 5% slower.

**P6 (model accuracy, rnd only).**
- Error = (pred − meas)/meas, with predictions taken row by row from `predictions_numeric.txt` for the S actually used.
- **Online:** 30 cells (static and TierZK × 3 loads × 5 seeds); median |error| ≤ 10% and maximum ≤ 25%.
- **Offline:** 12 Pareto points with tiles 2^24 and 2^25 (D 2/3 × B 1/2/3); median |error| ≤ 5%.
- **Falsified if** a bound is exceeded. The paper then calls the model approximate and makes no claim that the configuration choice is optimal.

**P7 (correctness).**
- A process passes iff all of the following hold:
  - its meta file shows exit=0;
  - every `tierzk_groth16` line has fails=0, if any;
  - every `tierzk_online` line has msm_mismatch=0;
  - its reference line has checks_failed=0;
  - every expected output line is present (a missing line counts as a failure).
- The preflight negative test must report correct=MISMATCH.
- Every proof assembled by zkreal from the real-circuit runs must verify, equal the arkworks reference, and reject a corrupted MSM.
- Coverage: the ring sums are exported by the carousel path. The offline stream and static paths are checked byte-for-byte against the native reference inside the harness, and the native result is itself verified by pairing.
- **Any failure invalidates the whole process,** which is then reported and excluded.

**P8 (memory).**
- For the chosen S, the vram-stage online-phase NVML peak is below 24 GiB (true by construction when S = 3).
- The S = 2 configuration's online peak is also reported.
- Whole-process NVML peaks of every timed process are recorded (gate_labels.txt).
- Disclosure: processes that build the native reference, and offline processes at B = 3, are expected to exceed 24 GiB briefly.
- Predicted pinned host memory is at most 14 848 MiB per process; the stage aborts otherwise.

## Analysis rules
- **Main analysis:** all valid processes.
- **Sensitivity analysis:** only processes with gate = exclusive at the start AND others_at_end = none. Both analyses are reported.
- **Statistics:**
  - Comparisons are paired per seed.
  - Reported: median, minimum–maximum over seeds, and the number of seeds in favour.
  - Only a sign test is used (n = 5; the minimum two-sided p is 0.0625, so no significance claim is made per cell).
- **Exclusions:** none, except P7 failures, and then only whole processes.
