#!/bin/bash
P=$HOME/data/work/p4
for s in pf m24 m26; do echo "===== $s $(date -Is)"; bash $P/p4_job.sh $s > $P/job_${s}_${SLURM_JOB_ID}.log 2>&1; tail -4 $P/job_${s}_${SLURM_JOB_ID}.log; done
echo "===== done $(date -Is)"
