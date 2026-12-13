#!/bin/bash
# One online process of E12a (PLAN.md 2e): static batching whose warm prefetch reads the first D streamed tiles (st2, binary
# v13p6 with TZ_PREFETCH=streamed) and TierZK on the same 50 Poisson arrivals, S = 2, tiles 2^24, D = 2; otherwise exactly
# as tz/run/cell.sh of E7. The load is the E7 load of the same configuration and rho: checked against the E7 job's lambdas.tsv.
# Usage: tz/run/cell_e12a.sh <state dir> <cfg> <rho> <seed> <static_first|tierzk_first> <lambda>
set -uo pipefail
ST=$1; CFG=$2; RHO=$3; SEED=$4; ORD=$5; LAM=$6; D="$(dirname "$0")"; source "$D/env.sh"; source "$D/gate.sh"; mkdir -p "$ST/on"
P6="$BIN/tierzk_groth16_v13p6"; E7L="$LAB_DATA/tz/e7/full/lambdas.tsv"
E=$(cfg_env "$CFG") || exit 2
L7=$(awk -v c="$CFG" -v r="$RHO" '$1==c && $2==r {print $3}' "$E7L" 2>/dev/null)
[ "$L7" = "$LAM" ] || { echo "lambda $LAM differs from the E7 load '$L7' for $CFG rho=$RHO ($E7L)"; exit 3; }
SC=online-greedy:24:2:b2:hf:w; TC=online-carousel:24:2:b2:hf
[ "$ORD" = static_first ] && CF="$SC $TC" || CF="$TC $SC"
N="${CFG}_r${RHO}_s${SEED}_st2"
idle_gate 1800 "$ST/gate.log"; monitor_start "$ST/on/$N.shared"
r0=$(nvme_read_mib); t0=$(date -Is)
env $E TZ_PREFETCH=streamed TZ_G2="$G2" TZ_FREE_REF=1 TZ_EVENTS=1 TZ_LAMBDA="$LAM" TZ_NARR=50 TZ_SEED="$SEED" TZ_NORM=1 "$P6" "$K26" 1 20 4 $CF > "$ST/on/$N.out" 2>&1; rc=$?
r1=$(nvme_read_mib); monitor_stop
cat "$ST/on/$N.out"
PF=$(python3 -I "$D/pfcheck.py" "$ST/on/$N.out" "$CFG"); echo "$PF"
S=$(python3 -I "$D/summarize.py" "$ST/on/$N.out" "cfg=$CFG" "rho=$RHO" "seed=$SEED" "lambda=$LAM" "order=$ORD" "gate=$IDLE_STATE" \
  "shared=$([ -s "$ST/on/$N.shared" ] && echo 1 || echo 0)" "nvme_read_mib=$((r1 - r0))" "exit=$rc" "start=$t0")
case "$PF" in *pf_ok=1*) echo "$S" | sed 's/ cell_ok=1$/ prefetch_ok=1 e12a_ok=1/; s/ cell_ok=0$/ prefetch_ok=1 e12a_ok=0/' ;;
  *) echo "$S" | sed 's/ cell_ok=[01]$/ prefetch_ok=0 e12a_ok=0/' ;; esac
