#!/bin/bash
# One online process of E12c (PLAN.md 2e): st2 (static batching with the streamed prefetch, v13p6 built for sm_90) and
# TierZK on the same 50 Poisson arrivals, S = 2, tiles 2^24, D = 2, on one MIG 2g.35gb slice of an H200. The load comes from
# <state>/lambdas.tsv, written by tz/model/recal_e12c.py after the offline stage of the same job.
# Usage: tz/run/cell_e12c.sh <state dir> <cfg> <rho> <seed> <static_first|tierzk_first>
set -uo pipefail
ST=$1; CFG=$2; RHO=$3; SEED=$4; ORD=$5; D="$(dirname "$0")"; source "$D/env_hpc.sh"; source "$D/gate_hpc.sh"; mkdir -p "$ST/on"
E=$(cfg_env "$ST" "$CFG") || exit 2; K=$(cfg_k "$ST" "$CFG"); read -r K26 G2 <<< "$(cfg_keys "$CFG")"
LAM=$(awk -v c="$CFG" -v r="$RHO" '$1==c && $2==r {print $3}' "$ST/lambdas.tsv" 2>/dev/null)
[ -n "$LAM" ] || { echo "no lambda for $CFG rho=$RHO in $ST/lambdas.tsv"; exit 3; }
SC=online-greedy:24:2:b2:hf:w; TC=online-carousel:24:2:b2:hf
[ "$ORD" = static_first ] && CF="$SC $TC" || CF="$TC $SC"
N="${CFG}_r${RHO}_s${SEED}"
idle_gate 0 "$ST/gate.log"; monitor_start "$ST/on/$N.shared"
r0=$(nvme_read_mib); t0=$(date -Is)
env $E TZ_PREFETCH=streamed TZ_G2="$G2" TZ_FREE_REF=1 TZ_EVENTS=1 TZ_LAMBDA="$LAM" TZ_NARR=50 TZ_SEED="$SEED" TZ_NORM=1 "$P6" "$K26" 1 20 4 $CF > "$ST/on/$N.out" 2>&1; rc=$?
r1=$(nvme_read_mib); monitor_stop
cat "$ST/on/$N.out"
PF=$(python3 -I "$D/pfcheck.py" "$ST/on/$N.out" "even_k$K"); echo "$PF"
S=$(python3 -I "$D/summarize.py" "$ST/on/$N.out" "cfg=$CFG" "k=$K" "rho=$RHO" "seed=$SEED" "lambda=$LAM" "order=$ORD" "gate=$IDLE_STATE" \
  "foreign=$([ -s "$ST/on/$N.shared" ] && echo 1 || echo 0)" "nvme_read_mib=$(( ${r1:-0} - ${r0:-0} ))" "exit=$rc" "start=$t0")
case "$PF" in *pf_ok=1*) echo "$S" | sed 's/ cell_ok=1$/ prefetch_ok=1 e12c_ok=1/; s/ cell_ok=0$/ prefetch_ok=1 e12c_ok=0/' ;;
  *) echo "$S" | sed 's/ cell_ok=[01]$/ prefetch_ok=0 e12c_ok=0/' ;; esac
