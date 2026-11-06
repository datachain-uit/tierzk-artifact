# Main measurement campaign

Run with `bash cfinal_run_all.sh` on an otherwise idle Slurm node. It submits two jobs:
- Job A (offline): preflight, the device-memory rule that fixes S, the real-circuit runs, offline runs at 2^24–2^26 for three workloads, and the memory–time sweep at 2^26.
- Job B (online): 3 workloads × 3 loads × 5 seeds × {single-proof streaming, static batching, TierZK}.

Every timed process first waits for the GPU to be idle (at most 30 min), is labelled undisturbed or shared, and samples per-process device memory with NVML. The inputs frozen before the runs (md5 recorded in `prepared.txt` inside the result tarballs) are the files of this folder: `tierzk_groth16.cu` (prover v13), `params.env`, `predictions_cfinal.md`, `predictions_numeric.txt`, `make_predictions.py`, the cost model `tierzk_model2.py` with its calibration `calib.json`, and the scripts. `tierzk_model2_before_static_fix.py` is the earlier model version that the run script also archives.

The scripts are kept as run; their paths refer to the measurement server.
