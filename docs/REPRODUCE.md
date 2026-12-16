# Reproducing the paper

## Paper result → code → raw data

| Paper result | Code | Raw data |
|---|---|---|
| Model calibration (Section IV-F) | `campaigns/c4cal/`; model: `campaigns/cfinal/tierzk_model2.py` | `results/c4pre_results.tar.gz` (job 157) |
| Sections II-C and V-D, Table III, Fig. S3, Tables S3–S4 (offline); rule for the number of proof slots S (Section IV-F); real-circuit proofs (Section V-B) | `campaigns/cfinal/` (job A) | `results/cfinal_results_A.tar.gz` |
| Figs. 3–4, Section V-C, Table S2 (online, five seeds) | `campaigns/cfinal/` (job B) | `results/cfinal_results_B.tar.gz`, which also contains all of job A |
| Predictions and outcomes (Table S1), model accuracy (Supplemental App. B, Fig. S1) | `campaigns/cfinal/predictions_*`, `analysis/score_cfinal.py` | `results/cfinal_scoreAB.md` (final score). `results/cfinal_scoreA.md` is the interim score after job A only; P1 and P6 read FALSIFIED there because the online runs did not exist yet. |
| Proof verification (Section V-B) | `circuits/`, `tools/zkreal/` | `results/zkreal_assemble_cfinalA.log`, `results/p2_rj_assemble.log` |
| Table S5 (S = 4/8, key resident, 2^24 direct and page cache, 300 arrivals); 50 real-circuit runs (Section V-B) | `campaigns/p2/` | `results/p2_results.tar.gz` |
| 20 seeds and component-boundary admission (Section V-C), 2^26 page cache, Table S6 | `campaigns/p3/` | `results/p3_results.tar.gz` |
| Repeated vs all-distinct base points (Section IV-G, Supplemental App. C) | `campaigns/p4/` (`analyze_p4.py`) | `results/p4_results.tar.gz` |
| Supporting analyses that the paper does not report: out-of-sample error at 2^25 ("Table 3" in the output is Table III of the paper), recalibrated predictions, model below R/M 1.7 | `analysis/recal_*.py`, `analysis/posthoc_model.py` | `analysis/recal_*_out.txt`, `results/posthoc_model_out.txt` |

Each run writes, next to its output:
- a `.meta` file with the arguments, the sppark commit, the GPU state at start and end, the Slurm queue and the exit status;
- a GPU trace (utilization, device memory, SM clock, power) and a `.sys.log` with the disk counters.

The md5 of the binaries and frozen inputs is recorded in `prepared.txt` (main campaign) and in `*_prepared.txt` and `MD5SUMS` (P2–P4), inside the tarballs. A run is labelled `shared=1` if another user's GPU job appeared during it; such runs are excluded from the primary analysis. In `p3_results.tar.gz`, the other user's login in `p3/shared.log` is replaced by `other_user`.

## Rerunning the experiments

The campaign folders are byte-identical to what was run. Their scripts assume the following layout on the measurement server; recreate it, or edit the paths:

| Server path | Content | Where to get it |
|---|---|---|
| `~/env.sh` | Loads CUDA (`nvcc` on `PATH`) | your system |
| `~/data/work/sppark`, blst | Libraries | sppark commit `69440fd`; blst |
| `~/data/work/tierzk/` | `run_g16c4.sh`, `build_g16v13.sh`, `tierzk_groth16_v13.cu` and the binary `tierzk_groth16_v13` | `campaigns/run_g16c4.sh`, `campaigns/build_g16v13.sh` (writes the binary), `campaigns/cfinal/tierzk_groth16.cu` (renamed) |
| `~/tierzk_nvme/` | `bases_g1_lg{24,25,26}.bin`, `bases_g1_lg22_k22.bin`, `bases_g2_lg24.bin` | `gen_bases 24|25|26 <file>`, `gen_bases 22 bases_g1_lg22_k22.bin 22 2`, `gen_g2bases bases_g2_lg24.bin 24` |
| `<bundle>/real_sha/`, `<bundle>/real_merkle/` (main campaign) | `zkreal export` output, plus `MD5SUMS` (`md5sum * > MD5SUMS`) | `circuits/README.md` |

Then run, in order:
1. `bash campaigns/c4cal/c4cal_run_all.sh`: the calibration traces.
2. `bash campaigns/cfinal/cfinal_run_all.sh`: the main campaign. It checks the md5 of the prover source and of the real-circuit files, records the md5 of all frozen inputs in `prepared.txt`, and submits job A (offline) and job B (online).
3. `bash campaigns/p2/post_run_all.sh`, `bash campaigns/p3/p3_run_all.sh` and `bash campaigns/p4/p4_run_all.sh`: the post hoc campaigns. Each checks its `MD5SUMS`; P2 and P3 build their prover from `build_g16v13.sh`, and P4 reuses the P3 binary and writes its all-distinct base files with `gen_g1distinct.cpp`.

Every timed process first waits until the GPU has been idle for about 60 s.

On another system, two checks need attention: `c4cal_run_all.sh` writes into `~/data/work/c4pre`, which must exist, and `p4_run_all.sh` accepts only the P3 binary with md5 `ac11cb1c`, which a rebuild will not reproduce; edit that check after building v13p3.

## Rerunning the analysis from the raw data

Requires Python 3.10+ (standard library only). Every output below is identical to the stored file. The only exception is `calib.json`, which agrees to about 15 significant digits because of floating-point summation order.

```bash
mkdir -p data/c4 data/cf data/cfA data/p2 data/p3 data/p4
tar xzf results/c4pre_results.tar.gz -C data/c4
tar xzf results/cfinal_results_A.tar.gz -C data/cfA
tar xzf results/cfinal_results_B.tar.gz -C data/cf
tar xzf results/p2_results.tar.gz -C data/p2 && tar xzf results/p3_results.tar.gz -C data/p3 && tar xzf results/p4_results.tar.gz -C data/p4
M=campaigns/cfinal

(cd data/c4 && cp ../../$M/tierzk_model2.py . && python3 tierzk_model2.py calibrate "runs/g16_c4pre_cal26*_157.out")  # calib.json ≈ $M/calib.json
(mkdir -p data/pred && cd data/pred && cp ../../$M/{tierzk_model2.py,calib.json,make_predictions.py} . && python3 make_predictions.py)  # = $M/predictions_numeric.txt
python3 analysis/score_cfinal.py data/cfA --out scoreA.md      # = results/cfinal_scoreA.md
python3 analysis/score_cfinal.py data/cf  --out scoreAB.md     # = results/cfinal_scoreAB.md
python3 -I campaigns/p2/pred_sb.py $M                          # = campaigns/p2/pred_sb_out.txt
python3 -I campaigns/p3/pred_p3.py $M                          # = campaigns/p3/pred_p3_out.txt
python3 -I analysis/posthoc_model.py $M                        # = results/posthoc_model_out.txt
mkdir -p data/p2/recal data/p3/recal && cp $M/tierzk_model2.py data/p2/recal/ && cp $M/tierzk_model2.py data/p3/recal/
(cd data/p2/recal && python3 ../../../analysis/recal_fs.py)    # = analysis/recal_fs_out.txt
(cd data/p3/recal && python3 ../../../analysis/recal_c26.py)   # = analysis/recal_c26_out.txt
python3 -I campaigns/p4/analyze_p4.py data/p4                  # ratios of Supplemental App. C
```

Some statistics in the paper have no program here and are computed directly from the `.out` files: the 95% t-intervals over five seeds (4 degrees of freedom), the exact two-sided Wilcoxon signed-rank tests on the paired mean latencies of the 20-seed runs, the analyses that discard the first 10 or 20 proofs, the blocks of 50 proofs in the 300-arrival runs, the pooled 99th percentiles (linear interpolation over 250 proofs), the split by policy order, and the waiting and service times of Fig. 4. They use the `tierzk_online` lines (per run: mean latency, p90 = the 45th of the 50 sorted latencies, throughput) and the `# ev` lines (per proof: arrival, admission, join tile, completion).
