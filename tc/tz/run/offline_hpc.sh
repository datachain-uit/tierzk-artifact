#!/bin/bash
# One offline process of E12c (as tz/run/offline.sh of E7): native reference, then stream:24:2:b1:hf and stream:24:2:b2:hf,
# 1 warm-up and 10 repetitions, per-tile traces, on the MIG slice. Usage: tz/run/offline_hpc.sh <state dir> <cfg>
set -uo pipefail
ST=$1; CFG=$2; D="$(dirname "$0")"; source "$D/env_hpc.sh"; source "$D/gate_hpc.sh"; mkdir -p "$ST/off"
E=$(cfg_env "$ST" "$CFG") || exit 2; read -r K26 G2 <<< "$(cfg_keys "$CFG")"
idle_gate 0 "$ST/gate.log"; monitor_start "$ST/off/$CFG.shared"
r0=$(nvme_read_mib)
env $E TZ_G2="$G2" TZ_FREE_REF=1 TZ_TRACE=1 "$P6" "$K26" 10 20 4 stream:24:2:b1:hf stream:24:2:b2:hf > "$ST/off/$CFG.out" 2>&1; rc=$?
r1=$(nvme_read_mib); monitor_stop
cat "$ST/off/$CFG.out"
f="$ST/off/$CFG.out"; ok=1
[ $rc = 0 ] || ok=0; grep -q 'checks_failed=0' "$f" || ok=0
grep '^# warmup' "$f" | grep -qv 'correct=OK' && ok=0
[ "$(grep '^tierzk_groth16,' "$f" | grep -c 'fails=0')" = 2 ] || ok=0
b1=$(grep '^tierzk_groth16,.*cfg=stream:24:2:b1:hf,' "$f" | grep -o 'per_proof_med_ms=[0-9.]*' | cut -d= -f2)
b2=$(grep '^tierzk_groth16,.*cfg=stream:24:2:b2:hf,' "$f" | grep -o 'per_proof_med_ms=[0-9.]*' | cut -d= -f2)
echo "offline cfg=$CFG k=$(cfg_k "$ST" "$CFG") gate=$IDLE_STATE nvme_read_mib=$(( ${r1:-0} - ${r0:-0} )) b1_ms=${b1:-nan} b2_ms=${b2:-nan} exit=$rc offline_ok=$ok"
