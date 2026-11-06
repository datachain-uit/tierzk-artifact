#!/bin/bash
P=$HOME/data/work/p3
for s in pf cb_on c26_off c26_on; do
  echo "===== $s $(date -Is)"; bash $P/p3_job.sh $s > $P/job_${s}_${SLURM_JOB_ID}.log 2>&1; tail -4 $P/job_${s}_${SLURM_JOB_ID}.log
done; echo "===== done $(date -Is)"
