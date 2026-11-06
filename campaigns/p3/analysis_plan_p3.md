# Campaign P3 (2026-11-03): analysis plan, fixed before the runs

**Purpose.** P3 is the last experiment for the paper (scope decision of 2026-11-03). It answers three reviewer points:
1. Is admission at every tile boundary needed, or is admission at the five key-component boundaries enough (the model predicts 24.5% vs 20.8%)?
2. The campaign has only five seeds per load, so no significance test is possible.
3. The operating region at n = 2^26 has measured points only at R/M 2.5 and 0, with nothing in between.

All P3 results are reported as post hoc. They do not change any campaign result. This file's md5 is recorded in `p3_prepared.txt` before the first measurement.

**Binary.** `tierzk_groth16_v13p3` is v13p2 plus one configuration flag, `cb`, for `online-carousel`: a proof may join only at the first tile of a key component. Without `cb` the program is identical to v13p2, which is itself identical to the frozen v13 when its switches are off. The diff against v13 is in `v13p3.diff`.

**Common settings.** Sparse workload, n = 2^26, S = 2, tiles of 2^24, D = 2, H first, 50 arrivals rescaled to the nominal rate, idle gate before every process. A sharing monitor labels a run `shared=1` if another user's GPU job or process appears; such runs are analysed separately. The program never stops its own processes.

## Stage cb_on: tile-boundary vs component-boundary admission, 20 seeds
- **Runs:** loads λ = 0.15, 0.21 and 0.28 proofs/s, the campaign loads. Seeds: 101, 103, 107, 109, 113 (the campaign seeds) and 127, 131, 137, 139, 149, 151, 157, 163, 167, 173, 179, 181, 191, 193 and 197. Each process runs three policies on the same arrivals: static batching (warm), TierZK and TierZK-cb. The policy order cycles through all six permutations by seed index.
- **Primary analysis, per load and with 20 paired seeds:**
  - (a) TierZK vs static batching;
  - (b) TierZK vs TierZK-cb.
  - For each: the median and range of the paired reduction of the mean latency, the number of seeds in favour, and an exact two-sided Wilcoxon signed-rank test on the paired differences of mean latency.
  - Also the 90th percentile, reported in the same way.
- **Joins:** check that every TierZK-cb join is at a component start (tile 0, 4, 8, 12 or 16 of the 24-tile ring).
- **Replication:** for the five campaign seeds, compare static and TierZK with the campaign values (same seeds and loads, but the v13p3 binary and a different day). Report the median absolute difference of the mean latency.
- **Predictions (frozen model, from `pred_p3_out.txt`), median over 20 seeds:**

  | λ | Tile boundary | Component boundary | Tile better than component |
  |---|---|---|---|
  | 0.15 | 22.8% | 20.0% | 20/20 seeds |
  | 0.21 | 24.3% | 22.2% | 19/20 seeds |
  | 0.28 | 23.9% | 20.5% | 18/20 seeds |

- **Reporting rule:**
  - Report every value, whatever its direction.
  - The paper says "admission at every tile boundary matters" only if TierZK beats TierZK-cb with Wilcoxon p < 0.05 at at least two of the three loads. Otherwise it says the difference was not resolved, or that component-boundary admission captures most of the gain.

## Stages c26_off and c26_on: page-cache reads at n = 2^26
- **Runs:** reads go through the page cache (TZ_NODIRECT). The base files total 9 GiB of unique data and are re-read into the cache before every process.
- **c26_off:** 3 repetitions of stream:24:2:b1:hf and stream:24:2:b2:hf, with traces. Capacity is 1 / (per-proof median at B = 2), and λ = 0.45, 0.65 and 0.85 × capacity.
- **c26_on:** static batching vs TierZK at those loads, the five campaign seeds, alternating order.
- **Estimate (not a calibrated prediction).** The frozen model, with the 2^26 read time scaled by 77/122 (the ratio measured at 2^24 in P2), gives:
  - R/M about 1.57, capacity about 0.399 proofs/s;
  - reductions of 12.1 / 12.1 / 13.3%.
  - After the runs, the model will be recalibrated from the c26_off traces, as for fs in P2.
- **Validity:** the NVMe read counters in `sys.log` must stay nearly constant during the online runs; otherwise the page cache was evicted and the run is flagged.
- **Analysis:** measured R/M from the traces; median and range of the reduction over seeds; seeds in favour; p90.
- **Reporting rule:** report all values. This point extends the same-size comparison at 2^26 from R/M 2.5 and 0 with one intermediate point.

## Validity, all stages
- Every MSM result is compared with the reference in every process; a mismatch invalidates the process.
- Runs labelled `shared=1` or with gate≠exclusive are reported separately and excluded from the primary analysis.
