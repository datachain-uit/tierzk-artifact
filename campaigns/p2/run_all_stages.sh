#!/bin/bash
P=$HOME/data/work/post
for s in pf kv_off kv_on sb_off sb_on rj fs_off_direct fs_off_cache fs_on_direct fs_on_cache lr; do
  echo "===== $s $(date -Is)"; bash $P/post_job.sh $s > $P/job_${s}_${SLURM_JOB_ID}.log 2>&1; tail -4 $P/job_${s}_${SLURM_JOB_ID}.log
done; echo "===== done $(date -Is)"
