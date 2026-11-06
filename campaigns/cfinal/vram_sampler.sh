#!/bin/bash
# vram_sampler.sh <pid> <out.csv> <base_dev_MiB>: samples NVML per-process used memory of <pid> and the device total once per second
# until <pid> exits. The device baseline must be taken by the caller BEFORE the process is launched.
# Prints "peak_pid_MiB=<x> peak_dev_MiB=<y> base_dev_MiB=<z> pid_mem=<ok|na>". pid_mem=na means the driver did not report a
# numeric per-process value at least once (N/A, Insufficient Permissions, ...); by the pre-declared rule such a measurement is invalid.
P=$1; O=$2; base=${3:-0}
isnum() { [[ "$1" =~ ^[0-9]+$ ]]; }
echo "t,pid_MiB,dev_MiB" > $O; pk=0; pd=0; na=0; seen=0
while kill -0 $P 2>/dev/null; do
  m=$(nvidia-smi --query-compute-apps=pid,used_memory --format=csv,noheader,nounits 2>/dev/null | awk -F', *' -v p=$P '$1==p{print $2}' | head -1)
  d=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits 2>/dev/null | head -1 | tr -d ' ')
  if [ -n "$m" ]; then seen=1; isnum "$m" || { na=1; m=0; }; else m=0; fi   # empty = process has no CUDA context yet
  isnum "$d" || d=0
  echo "$(date +%s),$m,$d" >> $O; [ "$m" -gt "$pk" ] && pk=$m; [ "$d" -gt "$pd" ] && pd=$d; sleep 1
done
[ $seen = 0 ] && na=1
echo "peak_pid_MiB=$pk peak_dev_MiB=$pd base_dev_MiB=$base pid_mem=$([ $na = 1 ] && echo na || echo ok)"
