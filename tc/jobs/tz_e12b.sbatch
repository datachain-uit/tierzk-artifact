#!/usr/bin/env bash
#SBATCH --job-name=tz-e12b
#SBATCH --exclusive
#SBATCH --gres=gpu:1
#SBATCH --mem=32G
#SBATCH --time=3-00:00:00
#SBATCH --output=results/slurm-%x-%j.out
# E12b (PLAN.md 2e), whole node, after E12a: build and smoke tests of v13p7 (tz/prep13.sh), the pilot spec (prediction check and two
# processes with seeds outside the analysed set), then, only if the pilot passes, the 105 processes of specs/e12b.toml.
# po-reason: 105 online processes of three policies, about 10 minutes each (job 649), measured alone on the GPU as E7, E10 and E12a.
source jobs/common.sh
require_clean
bash tz/prep13.sh || { echo "E12b preparation failed: no measurement"; exit 4; }
python3 harness/bench.py run specs/e12b_pilot.toml --pilot --machine "$LAB_MACHINE"; rc=$?
mkdir -p "results/$LAB_MACHINE/E12b/pilot" && cp "$LAB_DATA/tz/e12b/pilot/gate.log" "results/$LAB_MACHINE/E12b/pilot/" 2>/dev/null
[ $rc = 0 ] || { echo "E12b pilot did not pass (exit $rc): no full run"; exit $rc; }
python3 harness/bench.py run specs/e12b.toml --machine "$LAB_MACHINE" --skip-pilot "pilot spec specs/e12b_pilot.toml passed earlier in this job (${SLURM_JOB_ID:-?}) with the same commit"; rc=$?
cp "$LAB_DATA/tz/e12b/full/gate.log" "results/$LAB_MACHINE/E12b/" 2>/dev/null
exit $rc
