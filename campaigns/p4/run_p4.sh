#!/bin/bash
# usage: BIN=<binary> run_p4.sh <tag> <bases.bin> <reps> <cfg...>
# Copy of run_p3.sh (campaign P3) with logs in runs_p4/.
BINX=${BIN:-$HOME/data/work/tierzk/tierzk_groth16_v13p3}
source $HOME/env.sh
TAG=$1; shift
BIN=$BINX
OUT=$HOME/data/work/runs_p4/g16_${TAG}_${SLURM_JOB_ID:-local}
mkdir -p $HOME/data/work/runs_p4
{
  echo "host=$(hostname) job=${SLURM_JOB_ID:-none} date=$(date -Is) bin=$BIN bin_md5=$(md5sum $BIN | cut -c1-32) TZ_NODIRECT=${TZ_NODIRECT:-0} TZ_KEYVRAM=${TZ_KEYVRAM:-0} TZ_G2=${TZ_G2:-none} args=$*"
  git -C $HOME/data/work/sppark log -1 --format='sppark=%H'
  echo "-- gpu at start"; nvidia-smi --query-gpu=name,driver_version,memory.used,utilization.gpu,clocks.sm,power.draw --format=csv,noheader
  echo "-- gpu compute apps at start"; nvidia-smi --query-compute-apps=pid,used_memory --format=csv,noheader
  echo "-- loadavg / mem"; cat /proc/loadavg; grep -E 'MemAvailable|^Cached' /proc/meminfo
  echo "-- squeue"; squeue -h -o '%i %u %T %b' | awk -v me=$USER '{if ($2 != me) $2 = "other"; print}' | head -20
} > $OUT.meta 2>&1
nvidia-smi --query-gpu=timestamp,utilization.gpu,memory.used,clocks.sm,power.draw --format=csv -l 1 > $OUT.gpu.csv &
G=$!
( while true; do echo "T $(date +%s.%N) $(cut -d' ' -f1 /proc/loadavg)"; awk '$3 ~ /^(nvme0n1p3|dm-[0-9]+|sd[a-z]+)$/' /proc/diskstats; sleep 1; done ) > $OUT.sys.log 2>/dev/null &
S=$!
$BIN "$@" | tee $OUT.out
RC=${PIPESTATUS[0]}
kill $G $S 2>/dev/null
{ echo "-- gpu at end"; nvidia-smi --query-gpu=memory.used,utilization.gpu,clocks.sm,power.draw --format=csv,noheader; echo "exit=$RC"; } >> $OUT.meta
echo "logs: $OUT.{meta,gpu.csv,sys.log,out}"
