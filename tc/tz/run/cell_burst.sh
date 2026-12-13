#!/bin/bash
# One online process of E10 (PLAN.md 2c): static batching (warm) and TierZK on the same 50 bursty arrivals (binary v13p5,
# TZ_ARRCV2), S = 2, tiles 2^24, D = 2; otherwise exactly as tz/run/cell.sh of E7. The load is the E7 load of the same
# configuration and rho: the job checks it against the E7 job's lambdas.tsv.
# Usage: tz/run/cell_burst.sh <state dir> <cfg> <rho> <seed> <static_first|tierzk_first> <cv2> <lambda>
set -uo pipefail
ST=$1; CFG=$2; RHO=$3; SEED=$4; ORD=$5; CV2=$6; LAM=$7; D="$(dirname "$0")"; source "$D/env.sh"; source "$D/gate.sh"; mkdir -p "$ST/on"
P5="$BIN/tierzk_groth16_v13p5"; E7L="$LAB_DATA/tz/e7/full/lambdas.tsv"
E=$(cfg_env "$CFG") || exit 2
L7=$(awk -v c="$CFG" -v r="$RHO" '$1==c && $2==r {print $3}' "$E7L" 2>/dev/null)
[ "$L7" = "$LAM" ] || { echo "lambda $LAM differs from the E7 load '$L7' for $CFG rho=$RHO ($E7L)"; exit 3; }
SC=online-greedy:24:2:b2:hf:w; TC=online-carousel:24:2:b2:hf
[ "$ORD" = static_first ] && CF="$SC $TC" || CF="$TC $SC"
N="${CFG}_r${RHO}_s${SEED}_cv${CV2}"
idle_gate 1800 "$ST/gate.log"; monitor_start "$ST/on/$N.shared"
r0=$(nvme_read_mib); t0=$(date -Is)
env $E TZ_G2="$G2" TZ_FREE_REF=1 TZ_EVENTS=1 TZ_ARRCV2="$CV2" TZ_LAMBDA="$LAM" TZ_NARR=50 TZ_SEED="$SEED" TZ_NORM=1 "$P5" "$K26" 1 20 4 $CF > "$ST/on/$N.out" 2>&1; rc=$?
r1=$(nvme_read_mib); monitor_stop
cat "$ST/on/$N.out"
A=$(python3 -I "$D/arrcheck.py" "$ST/on/$N.out" "$LAM" "$SEED" "$CV2"); echo "$A"
S=$(python3 -I "$D/summarize.py" "$ST/on/$N.out" "cfg=$CFG" "rho=$RHO" "seed=$SEED" "lambda=$LAM" "cv2=$CV2" "order=$ORD" "gate=$IDLE_STATE" \
  "shared=$([ -s "$ST/on/$N.shared" ] && echo 1 || echo 0)" "nvme_read_mib=$((r1 - r0))" "exit=$rc" "start=$t0")
case "$A" in *arr_ok=1*) echo "$S" | sed 's/ cell_ok=1$/ arrivals_ok=1 burst_ok=1/; s/ cell_ok=0$/ arrivals_ok=1 burst_ok=0/' ;;
  *) echo "$S" | sed 's/ cell_ok=[01]$/ arrivals_ok=0 burst_ok=0/' ;; esac
