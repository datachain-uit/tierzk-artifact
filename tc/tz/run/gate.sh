#!/bin/bash
# Idle gate and sharing monitor for timed TierZK processes on the shared uitgpu (ported from the TPDS campaigns,
# evidence_tpds/cfinal/idle_gate.sh md5 a81b153c, unchanged logic). Read-only: never touches other users' jobs.
#   idle_gate <max_wait_s> <logfile>   -> IDLE_STATE=exclusive|shared after QUIET_S quiet seconds (default 10 here: the E7
#                                         job holds the whole node with --exclusive, so the gate only guards against GPU
#                                         processes started outside Slurm; the campaigns used 60 s on a shard)
#   monitor_start <file> / monitor_stop -> every 2 s, one line per sample with another user's GPU job or GPU process
QUIET_S=${QUIET_S:-10}; UTIL_MAX=${UTIL_MAX:-5}
_others_jobs() { squeue -h -t R -w "$(hostname -s)" -o '%u|%i|%b' 2>/dev/null | awk -F'|' -v me="$USER" '$1!=me && $3 ~ /gpu|shard/ {print $1":"$2}' | paste -sd, -; }
_foreign_procs() {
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
monitor_start() {
  local f=$1; : > "$f"
  ( while :; do oj=$(_others_jobs); fp=$(_foreign_procs)
      [ -n "$oj$fp" ] && echo "$(date -Is) other_jobs=${oj:-none} foreign_gpu_procs=${fp:-none}" >> "$f"; sleep 2; done ) &
  MON_PID=$!
}
monitor_stop() { [ -n "${MON_PID:-}" ] && kill "$MON_PID" 2>/dev/null; wait "$MON_PID" 2>/dev/null; MON_PID=; }
