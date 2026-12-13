#!/usr/bin/env bash
#SBATCH --job-name=tz-e7-pilot
#SBATCH --exclusive
#SBATCH --gres=gpu:1
#SBATCH --mem=32G
#SBATCH --time=06:00:00
#SBATCH --output=results/slurm-%x-%j.out
# Pilot of E7/E8 (PLAN.md 2a): one process of every configuration type on the whole node; not used in the analysis.
source jobs/common.sh
require_clean
python3 harness/bench.py run specs/e7_pilot.toml --pilot --machine "$LAB_MACHINE"; rc=$?
mkdir -p "results/$LAB_MACHINE/E7/pilot" && cp "$LAB_DATA/tz/e7/pilot/gate.log" "$LAB_DATA/tz/e7/pilot/lambdas.tsv" "results/$LAB_MACHINE/E7/pilot/" 2>/dev/null
exit $rc
