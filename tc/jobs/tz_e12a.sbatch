#!/usr/bin/env bash
#SBATCH --job-name=tz-e12a
#SBATCH --exclusive
#SBATCH --gres=gpu:1
#SBATCH --mem=32G
#SBATCH --time=3-00:00:00
#SBATCH --output=results/slurm-%x-%j.out
# E12a (PLAN.md 2e), whole node: build and smoke tests of v13p6 (tz/prep12.sh), the pilot spec (prediction check and two
# processes with seeds outside the analysed set), then, only if the pilot passes, the 150 processes of specs/e12a.toml.
# po-reason: 150 online processes of about 6.6 minutes each (job 649), measured alone on the GPU as E7 and E10.
source jobs/common.sh
require_clean
bash tz/prep12.sh || { echo "E12a preparation failed: no measurement"; exit 4; }
python3 harness/bench.py run specs/e12a_pilot.toml --pilot --machine "$LAB_MACHINE"; rc=$?
mkdir -p "results/$LAB_MACHINE/E12a/pilot" && cp "$LAB_DATA/tz/e12a/pilot/gate.log" "results/$LAB_MACHINE/E12a/pilot/" 2>/dev/null
[ $rc = 0 ] || { echo "E12a pilot did not pass (exit $rc): no full run"; exit $rc; }
python3 harness/bench.py run specs/e12a.toml --machine "$LAB_MACHINE" --skip-pilot "pilot spec specs/e12a_pilot.toml passed earlier in this job (${SLURM_JOB_ID:-?}) with the same commit"; rc=$?
cp "$LAB_DATA/tz/e12a/full/gate.log" "results/$LAB_MACHINE/E12a/" 2>/dev/null
exit $rc
