# Post-hoc campaign P2 (2026-11-02): analysis plan fixed before the runs

Purpose: answer the reviewers' requests on (1) the operating region (faster storage), (2) the short online runs, and (3) pairing-verified proofs for joins inside every key component. These runs come after the main campaign and are reported as **post hoc**. They do not change any result of the main campaign. This file's md5 is recorded in `post_prepared.txt` before the first measurement.

Binary: `tierzk_groth16_v13` (frozen, md5 4694bdbd of the source) for stages rj, fs (direct) and lr, and `tierzk_groth16_v13p2` for stages kv and fs (cache). v13p2 is v13 with two switches, both off by default (the diff is in `v13p2.diff`):
- `TZ_NODIRECT=1` opens the key files without O_DIRECT, so reads go through the page cache.
- `TZ_KEYVRAM=1` copies the whole key into device memory once, after the native reference run, as tiles of the largest tile size in the command line; tiled passes then read their tile from device memory and do no storage reads. Native runs still read from storage.

## Stage kv: key held in device memory (sparse, n = 2^26, tiles 2^24, D = 2, S = 2)
Question: does the cooperative scan still help when the key fits in device memory, so that no tile is read from storage? At n = 2^26 the key is 36 GiB; with the online working set (about 22 GiB) the process holds about 58 GiB of device memory.
- **kv_off:** TZ_KEYVRAM=1, 3 repetitions of stream:24:2:b1:hf and stream:24:2:b2:hf, with per-tile traces (native is not repeated here: it reads from storage and is measured in the main campaign). The capacity is 1/(per-proof median of stream:24:2:b2:hf); λ = 0.45, 0.65, 0.85 × capacity.
- **kv_on:** TZ_KEYVRAM=1, static batching (warm) vs TierZK at 24:2:b2, 50 arrivals, seeds 101, 103, 107, 109, 113, alternating order, at the three loads above.
- **Prediction (from the frozen model before the runs):** the model's storage sweep gives a reduction of 3–4% at 2× faster storage and TierZK 5–11% slower at 4× faster storage. With no storage reads, the expected reduction is near zero or negative.
- **Analysis:** per load, mean-latency reduction per seed and its median and range over the five seeds; pooled p99; in-service time per proof from the event log. Report the measured key-in-VRAM capacity next to the storage capacity of the main campaign (0.325 proofs/s).
- **Reporting rule:** report all values whatever the sign. If TierZK is not faster at any of the three loads, the paper states that the scan helps only when tile reads dominate and gives the measured numbers. If TierZK is faster, the paper reports the size of the effect and does not attribute it to read sharing.
- **Device memory and sharing:** vram_peak/vram_cfg in these runs include the 36 GiB key (copied after the start reading). Each process passes the same idle gate as every other process; it is never stopped once started. A monitor records, every 2 s, whether another user's GPU job or GPU process is present (`kv_shared.log`). A run with another user present is labelled `shared=1` in gate_labels.txt; the main kv result uses only unlabelled runs, and shared runs are reported separately.

## Stage sb: larger device budget (sparse, n = 2^26, tiles 2^24, D = 2, key streamed from storage)
Question: how does the gain change when the prover may use more of the 96 GB device, i.e. more proof slots? The main campaign used S = 2 (21966 MiB peak); S = 4 and S = 8 need about 30 and 46 GiB.
- **sb_off:** 3 repetitions of stream:24:2:b4:hf and stream:24:2:b8:hf with traces; capacity per S = 1/(per-proof median); λ = 0.45, 0.65, 0.85 × capacity.
- **sb_on:** for S = 4 and 8: static batching (warm, batches of up to S) vs TierZK (S slots), 100 arrivals, seeds 101, 103, 107, alternating order.
- **Prediction (frozen model 84e73be3 / calib 422ae296, computed before the runs; `pred_sb.py`, output `pred_sb_out.txt`):** S=4: capacity 0.402 proofs/s; reduction 23.3 / 24.3 / 19.0% at ρ = 0.45 / 0.65 / 0.85. S=8: capacity 0.407 proofs/s; reduction 24.4 / 23.1 / 12.5%. The model thus expects almost no capacity gain beyond S = 4 (the pass becomes compute-bound) and a smaller latency gain at high load with S = 8.
- **Analysis:** per S and load, median and range of the paired reduction over seeds; pooled p50/p90/p99; measured capacity vs prediction; device-memory peak per process (vram_cfg).
- **Reporting rule:** report all values. The paper presents S = 2, 4, 8 as device budgets of about 22, 30 and 46 GiB.

## Stage rj: real circuits, joins in every component
- **Setup:**
  - SHA-256 and Merkle circuits (n = 2^17), real arkworks keys, `TZ_EXT`.
  - Online TierZK only, tiles 2^12, D = 2, S = 2, 9 proofs.
  - λ ∈ {0.5, 0.75, 1, 1.5, 2} proofs/s × seeds {7, 11, 13, 17, 19} (capacity is about 2.1 proofs/s with two slots).
  - A rotation takes about 0.94 s. When the scan is idle it pauses where the last proof finished, so joins at new positions need arrivals that overlap a proof in flight; rates below capacity give such overlaps without a standing queue, which would re-admit proofs at the same positions.
- **Analysis:**
  - Assemble and pairing-verify every exported proof with zkreal: verify, equal to arkworks' proof, and a corrupted H result is rejected.
  - Report the join tiles and which component each falls in (H 0–31, A 32–63, B1 64–95, L 96–127, B2 128–191).
- **Success:** every assembled proof verifies, and joins occur in all five components. If some component gets no join, report it as such.

## Stage fs: faster storage (sparse workload, n = 2^24, tiles 2^23 as in the main scaling runs, D = 2, S = 2)
Two read modes: `direct` (v13 binary, O_DIRECT from NVMe) and `cache` (v13p2 with TZ_NODIRECT=1; the 4.5 GiB of base files stay in the page cache). The cache mode runs only if the preflight shows a native read at least 10% faster than in direct mode; the measured read-time ratio is reported either way.

- **Offline (per mode):**
  - Configurations: native, stream:23:2:b1, stream:23:2:b2 with TZ_TRACE=1; 5 repetitions.
  - Capacity cap = 1000 / per_proof_med_ms(stream:23:2:b2).
- **Online (per mode):**
  - Loads λ = ρ × cap for ρ ∈ {0.45, 0.65, 0.85}.
  - Seeds 101, 103, 107, 109, 113; 50 arrivals.
  - Policies: static batching (warm) and TierZK, in alternating order per seed.
- **Analysis:**
  - Paired reduction of mean latency per seed: median, range, and number of seeds in favour, per mode and load.
  - Read time per tile r and MSM time per call per component are taken from the traces of each mode.
  - The frozen model code, recalibrated from the traces of each mode (run in a separate directory, so the main calibration file is untouched; ring for n = 2^24, tile 2^23), predicts the reduction for the same seeds and loads.
- **Expected direction (model, Section 9):** the reduction is smaller in `cache` mode than in `direct` mode, and it can become negative if `cache` makes reads several times faster than compute.
- **Reporting:** the measured outcome is reported whatever its sign, together with the measured read-time ratio between the two modes.

## Stage lr: long runs (sparse, n = 2^26, configuration of the main campaign)
- **Setup:**
  - λ = 0.28 (ρ = 0.85), 300 arrivals, seeds 101, 103, 107.
  - Policies: static batching (warm) and TierZK, alternating order.
- **Analysis (paired, per seed):**
  - Reduction of mean latency over all 300 proofs, and over proofs 50–299 (warm-up discarded).
  - Mean latency per block of 50 proofs, for both policies.
  - Pooled p50/p90/p99 (linear interpolation).
- **Success (descriptive):** report all values. The claim "TierZK lowers mean latency at high load" is supported if TierZK is lower in every seed over proofs 50–299.

## Validity
- Same rules as the main campaign: idle gate before each process, NVML sampling, others-at-end recorded.
- Cache mode: the base files are re-read into the page cache before every process; the device-read counters in sys.log are checked to confirm near-zero storage reads.
- Known confounds: direct mode always runs before cache mode; the binaries differ only by the two switches, which are off in direct mode; pf checks direct, cache and key-in-VRAM modes against the reference at n = 2^24.
- MSM results are compared with the reference in every process; any mismatch invalidates that process.
