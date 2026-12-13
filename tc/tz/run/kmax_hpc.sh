#!/bin/bash
# Largest number of resident key tiles that fits the MIG slice (E12c), found by bisection over k = 0..24 with the online
# path itself (st2 and TierZK, 2 proofs, key from the node copy): a k passes when the process ends with exit 0 and every
# proof equals the reference. kmax = largest passing k minus 1 (one tile of headroom for the long run). Writes <state>/kmax.
# Usage: tz/run/kmax_hpc.sh <state dir>
set -uo pipefail
ST=$1; D="$(dirname "$0")"; source "$D/env_hpc.sh"; mkdir -p "$ST/kmax_probes"
read -r K26 G2 <<< "$(cfg_keys loc_k0)"
try() { local k=$1 f="$ST/kmax_probes/k$1.out"
  env TZ_KEYVRAM_TILES="$k" TZ_PREFETCH=streamed TZ_G2="$G2" TZ_FREE_REF=1 TZ_LAMBDA=50 TZ_NARR=2 TZ_SEED=1 TZ_NORM=1 \
    "$P6" "$K26" 1 20 4 online-greedy:24:2:b2:hf:w online-carousel:24:2:b2:hf > "$f" 2>&1; local rc=$?
  local ok=0; [ $rc = 0 ] && [ "$(grep -c '^tierzk_online,.*msm_mismatch=0' "$f")" = 2 ] && grep -q 'checks_failed=0' "$f" && ok=1
  echo "probe k=$k exit=$rc ok=$ok $(grep -o 'vram_free_MiB=[0-9]*' "$f" | tail -1)" | tee -a "$ST/kmax_probes/probes.txt"; [ $ok = 1 ]; }
try 0 || { echo "kmax_ok=0 (k = 0 does not run on this slice)"; exit 1; }
lo=0; hi=25
while [ $((hi - lo)) -gt 1 ]; do mid=$(( (lo + hi) / 2 )); if try $mid; then lo=$mid; else hi=$mid; fi; done
km=$(( lo > 0 ? lo - 1 : 0 )); echo "$km" > "$ST/kmax"
echo "largest_passing_k=$lo kmax=$km kmax_ok=1"
