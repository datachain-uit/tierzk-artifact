# Experiments of the IEEE TC version (E7 to E12)

This folder holds the code, job specifications, raw results and analysis scripts of the experiments added for the IEEE
Transactions on Computers version of the paper. The campaigns of the earlier version (C-final, P2, P3, P4) are in
`../campaigns/` and `../results/` and are unchanged. Every file here is as it was run.

## Machines

| Name in the files | Machine | Used for |
|---|---|---|
| `uitgpu` | Main server: one NVIDIA RTX PRO 6000 Blackwell GPU in a shared Slurm cluster, key on local NVMe | E7, E9, E10, E12a, E12b |
| `hpc` | Second GPU: an NVIDIA H200 MIG 2g.35gb slice on the HPC-UIT cluster | E12c |

## Experiments

| ID | What | Prover | Specification and job | Raw results | Scoring | Paper |
|---|---|---|---|---|---|---|
| E7, E8 | Gain against R/M: k of the 24 key tiles kept in device memory, evenly spaced or as one block, and reads through the page cache | v13p4 | `specs/e7.toml`, `jobs/tz_e7.sbatch` | `results/uitgpu/E7/` | `tz/analysis/score_e7.py` | Section V-E (page cache), Supplemental Table S7 |
| E9 | Registered predictions of E7 and E8 and factor analysis with the per-tile model | model only | `specs/e9_pred.toml`, `jobs/local/tz_pred.sh` | `results/uitgpu/E9/`, `results/model/E9p2/` | `tz/analysis/e9_part2.py`, `tz/analysis/e9p2_*.py` | Section V-E |
| E10 | Bursty arrivals (H2, squared coefficient of variation 4) at k = 0 and k = 24 | v13p5 | `specs/e10.toml`, `jobs/tz_e10.sbatch` | `results/uitgpu/E10/` | `tz/analysis/score_e10.py` | Section V-C |
| E11 | Policy choice of the calibrated model against a throughput rule | model only | `tz/e11/` | `tz/e11/score_e11.txt`, `results/model/e11_on_e12.txt` | `tz/model/e11_isolation.py`, `tz/analysis/e11_on_e12.py` | Section V-F |
| E12a | Main server, k kept tiles, static batching that prefetches the first streamed tiles | v13p6 | `specs/e12a.toml`, `jobs/tz_e12a.sbatch` | `results/uitgpu/E12a/` | `tz/analysis/score_e12a.py` | Sections V-C, V-E and V-F, Tables IV and V, Supplemental Table S8 |
| E12b | Polynomial phase on a second CUDA stream (TierZK-PO), split of latency into waiting and service | v13p7 | `specs/e12b.toml`, `jobs/tz_e12b.sbatch` | `results/uitgpu/E12b/`, `results/model/wt_e12b.txt` | `tz/analysis/score_e12b.py`, `tz/analysis/wt_e12b.py` | Section V-E, Table IV, Supplemental Tables S9 and S10 |
| E12c | Second GPU: key on local NVMe with and without kept tiles, key on network storage | v13p6 (sm_90) | `specs/e12c.toml`, `jobs/tz_e12c.sbatch` | `results/hpc/E12c/` | `tz/analysis/score_e12c.py` | Sections V-C and V-F, Table V, Supplemental Table S11 |

`*_pilot.toml` are the pilot runs that preceded each full run. `results/slurm-*.out` are the Slurm outputs of the jobs.

## Registered predictions

Each prediction was committed before the runs it predicts:

| Experiment | Registered file |
|---|---|
| E7, E8 | `results/uitgpu/E9/*_pred_rm.csv` and `.meta.json` (written by `tz/model/pred_rm.py`) |
| E10 | `tz/e10/pred_burst_registered.json`, `.txt` |
| E11 | `tz/e11/pred_e11_registered.txt` |
| E12a | `tz/e12/pred_e12a_registered.json`, `.txt` |
| E12b | `tz/e12/pred_e12b_registered.json`, `.txt` |
| E12c | written by the job itself between its offline and online stage (`tz/model/recal_e12c.py`), before any online run |

Scripts and specifications refer to sections of the authors' experiment plan (`PLAN.md`). Its registered content is in
the files above, and its analysis rules are implemented in the scoring scripts. The plan with its commit history is
available to reviewers on request.

## Layout

| Path | Content |
|---|---|
| `tz/` | Prover versions v13p4 to v13p7 with their diffs, build and preparation scripts, run scripts of one process, the model and its extensions, analysis scripts (see `tz/README.md`) |
| `specs/` | One specification per run: configurations, inputs, output check, time budget |
| `jobs/` | Slurm jobs and local jobs; `jobs/common.sh` freezes the code of one commit before a job starts |
| `harness/bench.py` | Runner that executes a specification, records every repetition and writes `<stamp>.verdict.json` |
| `results/` | Raw results: per run `<stamp>_<bench>.csv`, `.meta.json`, logs, `<stamp>.progress.json` and `<stamp>.verdict.json` |

Each `verdict.json` records the sha256 of the specification it ran (`spec_sha`) and the commit of the code.

## Reproducing

Build and prepare on the target machine with `tz/prep.sh` (main server), `tz/prep10.sh`, `tz/prep12.sh` and
`tz/prep13.sh` (v13p5 to v13p7) or `tz/prep_hpc.sh` (H200), then submit the job of an experiment, for example
`sbatch jobs/tz_e12a.sbatch`. Score a finished run from this folder with the command in the first lines of its scoring
script, for example `python3 -I tz/analysis/score_e12a.py results/uitgpu/E12a tz/e12/pred_e12a_registered.json /tmp/score_e12a`.
`../MD5SUMS` lists the checksum of every file of the repository, this folder included.
