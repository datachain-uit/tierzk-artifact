# TierZK kit for experiments E7 to E12

Built from the prover of campaigns P3 and P4 (`../../src/tierzk_groth16.cu`, artifact commit c8b1b6a1) and extended for
the experiments listed in `../README.md`. Nothing here changes a number of the earlier campaigns.

| Path | What | Origin |
| --- | --- | --- |
| `src/tierzk_groth16_v13p3.cu` | prover of campaigns P3 and P4 (md5 db098aa1) | artifact `src/tierzk_groth16.cu`, unchanged |
| `src/tierzk_groth16_v13p4.cu`, `src/v13p4.diff` | v13p3 + `TZ_KEYVRAM_TILES=k` or `block:k` (part of the key in device memory), `res=` in trace lines, `take_ms` in event lines | new |
| `src/tierzk_groth16_v13p6.cu`, `src/v13p6.diff` | v13p5 + `TZ_PREFETCH=streamed`: static batching prefetches the first D streamed tiles of the next pass (E12a) | new |
| `prep12.sh`, `run/cell_e12a.sh`, `run/pfcheck.py`, `gen_e12a_spec.py`, `e12/` | E12a: build and smoke tests of v13p6, one online process, prefetch check, specs and cells, registered predictions | new |
| `src/tierzk_groth16_v13p7.cu`, `src/v13p7.diff` | v13p6 + cfg flag `po` (TierZK-PO: POLY on a second CUDA stream), `TZ_PO_EARLY` negative test (E12b) | new |
| `prep13.sh`, `run/cell_e12b.sh`, `run/pocheck.py`, `run/summarize3.py`, `model/po_model.py`, `model/pred_e12b.py`, `gen_e12b_spec.py` | E12b: build and smoke tests of v13p7, one online process of three policies, PO event check, summary, model of TierZK-PO, registered predictions, specs | new |
| `prep_hpc.sh`, `run/env_hpc.sh`, `run/gate_hpc.sh`, `run/kmax_hpc.sh`, `run/offline_hpc.sh`, `run/cell_e12c.sh`, `model/recal_e12c.py`, `gen_e12c_spec.py` | E12c on HPC-UIT (H200 MIG 2g.35gb): build for sm_90, base files and node copy, kmax probe, offline stage, recalibration and predictions, online process, specs | new |
| `tools/gen_bases.cpp`, `tools/gen_g2bases.cpp` | generators of the synthetic G1 and G2 base files | artifact `tools/gen_bases/`, unchanged |
| `model/tierzk_model2.py`, `model/calib.json` | frozen model and calibration (md5 84e73be3, 422ae296) | `../../campaigns/cfinal/`, unchanged |
| `model/tierzk_model_rv.py`, `model/test_model_rv.py` | per-tile read and MSM times on top of the frozen model; equivalence test | new |
| `model/pred_rm.py` | registered predictions of E7 and E8 | new |
| `inputs/g16_p2_kv_off_x_161.out` | P2 offline traces with the whole key in device memory (calibration of resident tiles) | `p2_results.tar.gz::runs_post/` |
| `inputs/g16_p3_c26_off_x_171.out` | P3 offline traces with reads through the page cache (E8 page-cache predictions) | `p3_results.tar.gz::runs_p3/` |
| `prep.sh` | uitgpu preparation: quota, toolchain, builds, base files on the home NVMe, smoke tests | new |

Jobs: `jobs/tz_prep.sbatch` (uitgpu, untimed), `jobs/local/tz_pred.sh` (ws, spec `specs/e9_pred.toml`).
