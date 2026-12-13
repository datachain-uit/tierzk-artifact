#!/bin/bash
# Gate and monitor of the E12c runs on HPC-UIT. A MIG slice has its own SMs, memory and L2, and the node always runs other
# users' jobs on other slices, so the uitgpu idle gate (tz/run/gate.sh) would always wait. Here the gate does not wait: it
# records the other GPU jobs on the node (IDLE_STATE=mig), and the monitor records every 2 s the GPU processes of other
# users that nvidia-smi shows to the job (data only; with MIG these may run on other slices).
_others_jobs() { squeue -h -t R -w "$(hostname -s)" -o '%u|%i|%b' 2>/dev/null | awk -F'|' -v me="$USER" '$1!=me && $3 ~ /gpu/ {n++} END {print n+0}'; }
_foreign_procs() {
  nvidia-smi --query-compute-apps=pid --format=csv,noheader 2>/dev/null | while read -r pid; do
    [ -z "$pid" ] && continue; u=$(ps -o user= -p "$pid" 2>/dev/null | tr -d ' '); [ "$u" != "$USER" ] && echo "${u:-unknown}:$pid"; done | paste -sd, -; }
idle_gate() { IDLE_STATE=mig; echo "$(date -Is) gate state=mig other_gpu_jobs_on_node=$(_others_jobs)" | tee -a "${2:-/dev/null}"; }
monitor_start() {
  local f=$1; : > "$f"
  ( while :; do fp=$(_foreign_procs); [ -n "$fp" ] && echo "$(date -Is) foreign_gpu_procs=$fp" >> "$f"; sleep 2; done ) &
  MON_PID=$!
}
monitor_stop() { [ -n "${MON_PID:-}" ] && kill "$MON_PID" 2>/dev/null; wait "$MON_PID" 2>/dev/null; MON_PID=; }
