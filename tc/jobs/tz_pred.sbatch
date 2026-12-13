#!/usr/bin/env bash
#SBATCH --job-name=tz-pred
#SBATCH --qos=normal
#SBATCH --cpus-per-task=1
#SBATCH --mem=2G
#SBATCH --time=00:30:00
#SBATCH --output=results/slurm-%x-%j.out
# E9 part 1 (CPU only, untimed): equivalence test of the model extension, then the registered predictions of E7 and E8.
source jobs/common.sh
require_clean
python3 harness/bench.py run specs/e9_pred.toml --machine "$LAB_MACHINE"
