#!/usr/bin/env bash
#SBATCH --job-name=tz-e12c
#SBATCH --account=uit
#SBATCH --partition=normal
#SBATCH --qos=mig2-35
#SBATCH --gres=gpu:2g.35gb:1
#SBATCH --cpus-per-task=8
#SBATCH --mem=64G
#SBATCH --time=3-00:00:00
#SBATCH --output=results/slurm-%x-%j.out
# E12c (PLAN.md 2e) on HPC-UIT, one MIG 2g.35gb slice of an H200: preparation (tz/prep_hpc.sh: build for sm_90, base files,
# copy on the node NVMe, smoke tests), the pilot spec, then, only if the pilot passes, specs/e12c.toml. One job for everything,
# since the machine asks one hour between two submissions.
# po-reason: kmax probe, offline stage and 45 online processes of two policies on one MIG slice; the slice is the experiment.
source jobs/common.sh
require_clean
export TZ_LOCAL="/tmp/tierzk-${SLURM_JOB_ID:-$$}"
trap 'rm -rf "$TZ_LOCAL"; [ -n "${LAB_WORKTREE:-}" ] && cd "$LAB_MAIN" && git worktree remove --force "$LAB_WORKTREE" >/dev/null 2>&1 || true' EXIT
bash tz/prep_hpc.sh || { echo "E12c preparation failed: no measurement"; exit 4; }
python3 harness/bench.py run specs/e12c_pilot.toml --pilot --machine "$LAB_MACHINE"; rc=$?
mkdir -p "results/$LAB_MACHINE/E12c/pilot" && cp "$LAB_DATA/tz/e12c/pilot/gate.log" "$LAB_DATA/tz/e12c/pilot/kmax" "$LAB_DATA/tz/e12c/pilot/lambdas.tsv" "results/$LAB_MACHINE/E12c/pilot/" 2>/dev/null
[ $rc = 0 ] || { echo "E12c pilot did not pass (exit $rc): no full run"; exit $rc; }
python3 harness/bench.py run specs/e12c.toml --machine "$LAB_MACHINE" --skip-pilot "pilot spec specs/e12c_pilot.toml passed earlier in this job (${SLURM_JOB_ID:-?}) with the same commit"; rc=$?
mkdir -p "results/$LAB_MACHINE/E12c" && cp "$LAB_DATA/tz/e12c/full/gate.log" "$LAB_DATA/tz/e12c/full/kmax" "$LAB_DATA/tz/e12c/full/lambdas.tsv" "$LAB_DATA/tz/e12c/full/kmax_probes/probes.txt" "results/$LAB_MACHINE/E12c/" 2>/dev/null
exit $rc
