#!/bin/bash
# One online process of E7/E8: static batching (warm) and TierZK on the same 50 Poisson arrivals, S = 2, tiles 2^24,
# D = 2. The load comes from <state>/lambdas.tsv (written by tz/model/recal_rm.py after the offline stage).
# Usage: tz/run/cell.sh <state dir> <cfg> <rho> <seed> <static_first|tierzk_first>
set -uo pipefail
ST=$1; CFG=$2; RHO=$3; SEED=$4; ORD=$5; D="$(dirname "$0")"; source "$D/env.sh"; source "$D/gate.sh"; mkdir -p "$ST/on"
E=$(cfg_env "$CFG") || exit 2
LAM=$(awk -v c="$CFG" -v r="$RHO" '$1==c && $2==r {print $3}' "$ST/lambdas.tsv" 2>/dev/null)
[ -n "$LAM" ] || { echo "no lambda for $CFG rho=$RHO in $ST/lambdas.tsv"; exit 3; }
SC=online-greedy:24:2:b2:hf:w; TC=online-carousel:24:2:b2:hf
[ "$ORD" = static_first ] && CF="$SC $TC" || CF="$TC $SC"
N="${CFG}_r${RHO}_s${SEED}"
[ "$CFG" = pc_k0 ] && warm_cache
idle_gate 1800 "$ST/gate.log"; monitor_start "$ST/on/$N.shared"
r0=$(nvme_read_mib); t0=$(date -Is)
env $E TZ_G2="$G2" TZ_FREE_REF=1 TZ_EVENTS=1 TZ_LAMBDA="$LAM" TZ_NARR=50 TZ_SEED="$SEED" TZ_NORM=1 "$P4" "$K26" 1 20 4 $CF > "$ST/on/$N.out" 2>&1; rc=$?
r1=$(nvme_read_mib); monitor_stop
cat "$ST/on/$N.out"
python3 -I "$D/summarize.py" "$ST/on/$N.out" "cfg=$CFG" "rho=$RHO" "seed=$SEED" "lambda=$LAM" "order=$ORD" "gate=$IDLE_STATE" \
  "shared=$([ -s "$ST/on/$N.shared" ] && echo 1 || echo 0)" "nvme_read_mib=$((r1 - r0))" "exit=$rc" "start=$t0"
