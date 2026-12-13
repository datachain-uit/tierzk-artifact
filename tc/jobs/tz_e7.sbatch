#!/usr/bin/env bash
#SBATCH --job-name=tz-e7
#SBATCH --exclusive
#SBATCH --gres=gpu:1
#SBATCH --mem=32G
#SBATCH --time=3-00:00:00
#SBATCH --output=results/slurm-%x-%j.out
# E7 and E8 (PLAN.md 2a): 13 offline processes, recalibration, 255 online processes in blocks by seed, whole node.
# The pilot is the separate spec specs/e7_pilot.toml (same code, every configuration type), run by jobs/tz_e7_pilot.sbatch.
source jobs/common.sh
require_clean
python3 harness/bench.py run specs/e7.toml --machine "$LAB_MACHINE" --skip-pilot "pilot spec specs/e7_pilot.toml passed on uitgpu with this code (results/uitgpu/E7/pilot)"; rc=$?
cp "$LAB_DATA/tz/e7/full/gate.log" "$LAB_DATA/tz/e7/full/lambdas.tsv" "results/$LAB_MACHINE/E7/" 2>/dev/null
exit $rc
