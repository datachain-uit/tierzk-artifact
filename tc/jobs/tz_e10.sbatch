#!/usr/bin/env bash
#SBATCH --job-name=tz-e10
#SBATCH --exclusive
#SBATCH --gres=gpu:1
#SBATCH --mem=32G
#SBATCH --time=12:00:00
#SBATCH --output=results/slurm-%x-%j.out
# E10 (PLAN.md 2c), whole node, after E7: build and smoke tests of v13p5 (tz/prep10.sh), the pilot spec (prediction check and
# two processes with seeds outside the analysed set), then, only if the pilot passes, the 30 processes of specs/e10.toml.
source jobs/common.sh
require_clean
bash tz/prep10.sh || { echo "E10 preparation failed: no measurement"; exit 4; }
python3 harness/bench.py run specs/e10_pilot.toml --pilot --machine "$LAB_MACHINE"; rc=$?
mkdir -p "results/$LAB_MACHINE/E10/pilot" && cp "$LAB_DATA/tz/e10/pilot/gate.log" "results/$LAB_MACHINE/E10/pilot/" 2>/dev/null
[ $rc = 0 ] || { echo "E10 pilot did not pass (exit $rc): no full run"; exit $rc; }
python3 harness/bench.py run specs/e10.toml --machine "$LAB_MACHINE" --skip-pilot "pilot spec specs/e10_pilot.toml passed earlier in this job (${SLURM_JOB_ID:-?}) with the same commit"; rc=$?
cp "$LAB_DATA/tz/e10/full/gate.log" "results/$LAB_MACHINE/E10/" 2>/dev/null
exit $rc
