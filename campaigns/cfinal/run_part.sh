#!/bin/bash
C=$HOME/data/work/cfinal; P=$1
for s in $(cat $C/order_$P.txt); do echo "===== $s $(date -Is)"; bash $C/cfinal_job.sh $s > $C/job_${s}_${SLURM_JOB_ID}.log 2>&1; tail -3 $C/job_${s}_${SLURM_JOB_ID}.log; done
bash $C/cfinal_job.sh pack $P; echo "===== done $(date -Is)"
