#!/usr/bin/env bash
#SBATCH --job-name=lab_smoke
#SBATCH --cpus-per-task=2
#SBATCH --mem=2G
#SBATCH --time=00:15:00
#SBATCH --output=results/slurm-%x-%j.out
# End-to-end test of the channel on a Slurm machine: runs specs/smoke.toml, results in results/<machine>/E0/.
source jobs/common.sh
require_clean
python3 harness/bench.py run specs/smoke.toml --machine "$LAB_MACHINE"
