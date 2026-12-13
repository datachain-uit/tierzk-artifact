#!/bin/bash
# One offline process of E7/E8: native reference, then stream:24:2:b1:hf and stream:24:2:b2:hf, 1 warm-up and 10
# repetitions, per-tile traces. Usage: tz/run/offline.sh <state dir> <cfg>
set -uo pipefail
ST=$1; CFG=$2; D="$(dirname "$0")"; source "$D/env.sh"; source "$D/gate.sh"; mkdir -p "$ST/off"
E=$(cfg_env "$CFG") || exit 2
[ "$CFG" = pc_k0 ] && warm_cache
idle_gate 1800 "$ST/gate.log"; monitor_start "$ST/off/$CFG.shared"
r0=$(nvme_read_mib)
env $E TZ_G2="$G2" TZ_FREE_REF=1 TZ_TRACE=1 "$P4" "$K26" 10 20 4 stream:24:2:b1:hf stream:24:2:b2:hf > "$ST/off/$CFG.out" 2>&1; rc=$?
r1=$(nvme_read_mib); monitor_stop
cat "$ST/off/$CFG.out"
f="$ST/off/$CFG.out"; ok=1
[ $rc = 0 ] || ok=0; grep -q 'checks_failed=0' "$f" || ok=0
grep '^# warmup' "$f" | grep -qv 'correct=OK' && ok=0
[ "$(grep '^tierzk_groth16,' "$f" | grep -c 'fails=0')" = 2 ] || ok=0
b1=$(grep '^tierzk_groth16,.*cfg=stream:24:2:b1:hf,' "$f" | grep -o 'per_proof_med_ms=[0-9.]*' | cut -d= -f2)
b2=$(grep '^tierzk_groth16,.*cfg=stream:24:2:b2:hf,' "$f" | grep -o 'per_proof_med_ms=[0-9.]*' | cut -d= -f2)
shared=$([ -s "$ST/off/$CFG.shared" ] && echo 1 || echo 0)
echo "offline cfg=$CFG gate=$IDLE_STATE shared=$shared nvme_read_mib=$((r1 - r0)) b1_ms=${b1:-nan} b2_ms=${b2:-nan} exit=$rc offline_ok=$ok"
