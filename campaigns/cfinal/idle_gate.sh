#!/bin/bash
# idle_gate.sh — wait until the shared GPU is idle (no other user's job/process), then return. Read-only: never touches other jobs.
# Usage (inside a Slurm job, before each timed repetition):
#   source idle_gate.sh; idle_gate <max_wait_s> <logfile>     -> sets IDLE_STATE=exclusive|shared and logs one line
# "exclusive" = for QUIET_S consecutive seconds: no RUNNING job of another user with a GPU gres on this node, no GPU compute
# process outside our own job, and GPU utilization <= UTIL_MAX %. Otherwise after max_wait_s it gives up: IDLE_STATE=shared.
QUIET_S=${QUIET_S:-60}; UTIL_MAX=${UTIL_MAX:-5}
_others_jobs() { squeue -h -t R -w "$(hostname -s)" -o '%u|%i|%b' 2>/dev/null | awk -F'|' -v me="$USER" '$1!=me && $3 ~ /gpu|shard/ {print $1":"$2}' | paste -sd, -; }
_foreign_procs() {   # GPU compute processes not belonging to our Slurm job's process tree (best effort: compare owner)
  nvidia-smi --query-compute-apps=pid,used_memory --format=csv,noheader,nounits 2>/dev/null | while IFS=', ' read -r pid mem; do
    [ -z "$pid" ] && continue; u=$(ps -o user= -p "$pid" 2>/dev/null | tr -d ' '); [ "$u" != "$USER" ] && echo "${u:-unknown}:$pid:${mem}MiB"; done | paste -sd, -; }
_util() { nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null | head -1 | tr -d ' '; }
idle_gate() {
  local maxw=${1:-1800} log=${2:-/dev/null} t0=$(date +%s) quiet=0 oj fp ut
  while :; do
    oj=$(_others_jobs); fp=$(_foreign_procs); ut=$(_util); ut=${ut:-100}
    if [ -z "$oj" ] && [ -z "$fp" ] && [ "$ut" -le "$UTIL_MAX" ]; then quiet=$((quiet+5)); else quiet=0; fi
    if [ $quiet -ge $QUIET_S ]; then IDLE_STATE=exclusive; break; fi
    if [ $(( $(date +%s) - t0 )) -ge $maxw ]; then IDLE_STATE=shared; break; fi
    sleep 5
  done
  echo "$(date -Is) idle_gate state=$IDLE_STATE waited_s=$(( $(date +%s) - t0 )) other_jobs=${oj:-none} foreign_gpu_procs=${fp:-none} util=$ut" | tee -a "$log"
}
