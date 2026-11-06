#!/bin/bash
# Re-run of the C4-pre calibration, split so that every process stays below the 16 GB job memory:
# host pinned memory = native buffer N*96 B (6 GiB at 2^26) + (D-1) tile buffers of the largest tile in the process.
# Uses the v13 binary already built by job 156. Queued after job 156 (tzc4pre).
set -uo pipefail
B=$(cd "$(dirname "$0")" && pwd); C=$HOME/data/work/c4pre
[ -x $HOME/data/work/tierzk/tierzk_groth16_v13 ] || { echo "ERROR: v13 binary missing"; exit 1; }
cp $B/c4cal_job.sh $C/; chmod +x $C/c4cal_job.sh
DEP=$(squeue -h -u $USER -n tzc4pre -o %i | paste -sd: -); DEPOPT=""; [ -n "$DEP" ] && DEPOPT="--dependency=afterany:$DEP" && echo "will start after job(s) $DEP"
sbatch -p main -A lab --gres=shard:1 --cpus-per-task=8 --mem=16G -t 01:30:00 -J tzc4cal $DEPOPT -o $C/job_cal_%j.log --wrap "bash $C/c4cal_job.sh cal26a; bash $C/c4cal_job.sh cal26b; bash $C/c4cal_job.sh pack"
sleep 2; squeue -u $USER
