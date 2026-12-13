#!/bin/bash
# One online process of E12b (PLAN.md 2e): st2 (static batching with the streamed prefetch), TierZK and TierZK-PO (POLY on a
# second stream) on the same 50 Poisson arrivals, binary v13p7 with TZ_PREFETCH=streamed, S = 2, tiles 2^24, D = 2; otherwise
# as tz/run/cell_e12a.sh. The policy order rotates with the seed (given as a list). The load is checked against the E7 job's lambdas.tsv.
# Usage: tz/run/cell_e12b.sh <state dir> <cfg> <rho> <seed> <order: three of st,tz,po joined by -> <lambda>
set -uo pipefail
ST=$1; CFG=$2; RHO=$3; SEED=$4; ORD=$5; LAM=$6; D="$(dirname "$0")"; source "$D/env.sh"; source "$D/gate.sh"; mkdir -p "$ST/on"
P7="$BIN/tierzk_groth16_v13p7"; E7L="$LAB_DATA/tz/e7/full/lambdas.tsv"
E=$(cfg_env "$CFG") || exit 2
L7=$(awk -v c="$CFG" -v r="$RHO" '$1==c && $2==r {print $3}' "$E7L" 2>/dev/null)
[ "$L7" = "$LAM" ] || { echo "lambda $LAM differs from the E7 load '$L7' for $CFG rho=$RHO ($E7L)"; exit 3; }
CF=""; for p in ${ORD//-/ }; do case $p in st) CF="$CF online-greedy:24:2:b2:hf:w" ;; tz) CF="$CF online-carousel:24:2:b2:hf" ;;
  po) CF="$CF online-carousel:24:2:b2:hf:po" ;; *) echo "bad order $ORD"; exit 2 ;; esac; done
N="${CFG}_r${RHO}_s${SEED}_po"
idle_gate 1800 "$ST/gate.log"; monitor_start "$ST/on/$N.shared"
r0=$(nvme_read_mib); t0=$(date -Is)
env $E TZ_PREFETCH=streamed TZ_G2="$G2" TZ_FREE_REF=1 TZ_EVENTS=1 TZ_LAMBDA="$LAM" TZ_NARR=50 TZ_SEED="$SEED" TZ_NORM=1 "$P7" "$K26" 1 20 4 $CF > "$ST/on/$N.out" 2>&1; rc=$?
r1=$(nvme_read_mib); monitor_stop
cat "$ST/on/$N.out"
PF=$(python3 -I "$D/pfcheck.py" "$ST/on/$N.out" "$CFG"); echo "$PF"
PO=$(python3 -I "$D/pocheck.py" "$ST/on/$N.out" 50); echo "$PO"
S=$(python3 -I "$D/summarize3.py" "$ST/on/$N.out" "cfg=$CFG" "rho=$RHO" "seed=$SEED" "lambda=$LAM" "order=$ORD" "gate=$IDLE_STATE" \
  "shared=$([ -s "$ST/on/$N.shared" ] && echo 1 || echo 0)" "nvme_read_mib=$((r1 - r0))" "exit=$rc" "start=$t0" "$(echo "$PO" | grep -o 'po_overlap=[0-9]*')")
if [[ "$PF" == *pf_ok=1* && "$PO" == *po_ok=1* && "$S" == *cell_ok=1 ]]; then echo "$S e12b_ok=1"; else echo "$S e12b_ok=0"; fi
