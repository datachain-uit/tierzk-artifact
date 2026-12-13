#!/usr/bin/env bash
# E12a preparation on uitgpu (untimed, first step of jobs/tz_e12a.sbatch from a frozen commit): toolchain as tz/prep10.sh, build
# of v13p6 (v13p5 + TZ_PREFETCH=streamed), and smoke tests at n = 2^20 (tiles 2^18, the same 24-tile ring as 2^26 with tiles
# 2^24): v13p6 without the switch gives the arrivals and results of v13p5; with TZ_PREFETCH=streamed both policies match the
# reference and the static configuration prefetches the first two streamed ring positions (tz/run/pfcheck.py) for even and
# block placements, including even k = 20, whose two positions 0 and 6 share a buffer under the ring-position rule of v13p5.
# Writes results/<machine>/prep/<stamp>-e12a/: prep.log, toolchain.txt, bin.MD5SUMS, smoke_*.txt, summary.txt.
# Exit 0 only if every check passes.
set -uo pipefail
STAMP=$(date +%Y%m%d-%H%M%S); OUT="results/${LAB_MACHINE:-uitgpu}/prep/$STAMP-e12a"; mkdir -p "$OUT"
exec > >(tee -a "$OUT/prep.log") 2>&1
OK=1; fail() { echo "FAIL: $*"; echo "FAIL: $*" >> "$OUT/summary.txt"; OK=0; }
pass() { echo "PASS: $*"; echo "PASS: $*" >> "$OUT/summary.txt"; }
SRC="$PWD/tz"; BIN="${LAB_DATA:-$HOME/data/lab-data/tierzk_tc}/tz/bin"; DEPS="${LAB_DATA:-$HOME/data/lab-data/tierzk_tc}/tz/deps"
KD="$HOME/tierzk_nvme"; mkdir -p "$BIN" "$DEPS"
echo "== prep e12a $STAMP on $(hostname) job ${SLURM_JOB_ID:-none} commit $(git rev-parse HEAD 2>/dev/null)"

echo "== 2. toolchain"
[ -f "$HOME/env.sh" ] && { echo "sourcing ~/env.sh"; source "$HOME/env.sh"; }
if command -v nvcc >/dev/null; then nvcc --version | tail -2; else fail "nvcc not found (no ~/env.sh or CUDA toolkit)"; fi
SPPARK="$HOME/data/work/sppark"
if [ ! -f "$SPPARK/util/all_gpus.cpp" ]; then
  SPPARK="$DEPS/sppark"
  [ -d "$SPPARK/.git" ] || git clone -q https://github.com/supranational/sppark "$SPPARK" || fail "clone sppark"
  git -C "$SPPARK" checkout -q 69440fd || fail "sppark commit 69440fd"
fi
echo "sppark: $SPPARK at $(git -C "$SPPARK" rev-parse --short=7 HEAD 2>/dev/null || echo 'no git')"
BLST_H=$(find "$HOME/data/.cargo/registry/src" -name blst.h -path '*bindings*' 2>/dev/null | head -1)
BLST_LIB=$(ls "$HOME"/data/target/release/build/blst-*/out/libblst.a 2>/dev/null | head -1)
if [ -n "$BLST_H" ] && [ -n "$BLST_LIB" ]; then
  BLST_ROOT=$(dirname "$(dirname "$BLST_H")"); BLST_LIBDIR=$(dirname "$BLST_LIB"); BLST_FROM="cargo registry ($BLST_ROOT)"
else
  BLST_ROOT="$DEPS/blst"
  [ -d "$BLST_ROOT/.git" ] || git clone -q https://github.com/supranational/blst "$BLST_ROOT" || fail "clone blst"
  [ -f "$BLST_ROOT/libblst.a" ] || (cd "$BLST_ROOT" && ./build.sh >/dev/null) || fail "build blst"
  BLST_LIBDIR="$BLST_ROOT"; BLST_FROM="git $(git -C "$BLST_ROOT" describe --tags --always 2>/dev/null)"
fi
echo "blst: $BLST_FROM, lib $BLST_LIBDIR/libblst.a"
{ echo "nvcc: $(nvcc --version 2>/dev/null | tail -1)"; echo "sppark: $SPPARK $(git -C "$SPPARK" rev-parse HEAD 2>/dev/null)"; echo "blst: $BLST_FROM"
  echo "g++: $(g++ --version | head -1)"; echo "python3: $(python3 --version 2>&1)"; nvidia-smi --query-gpu=name,driver_version --format=csv,noheader; } > "$OUT/toolchain.txt"


echo "== 3. build v13p6"
NVF="-std=c++17 -O3 -arch=sm_120 -D__ADX__ -DFEATURE_BLS12_381 -DTAKE_RESPONSIBILITY_FOR_ERROR_MESSAGE -Xcompiler -pthread -I$SPPARK -I$BLST_ROOT/src -I$BLST_ROOT/bindings"
if [ $OK = 1 ]; then
  nvcc $NVF "$SRC/src/tierzk_groth16_v13p6.cu" -x cu "$SPPARK/util/all_gpus.cpp" -L"$BLST_LIBDIR" -lblst -lpthread -o "$BIN/tierzk_groth16_v13p6.new" 2> "$OUT/build_v13p6.err" \
    && mv "$BIN/tierzk_groth16_v13p6.new" "$BIN/tierzk_groth16_v13p6" && pass "build v13p6" || { fail "build v13p6"; grep -i -m 20 error "$OUT/build_v13p6.err"; }
  [ -x "$BIN/tierzk_groth16_v13p5" ] || fail "v13p5 binary missing in $BIN (built by the E10 job)"
  (cd "$BIN" && md5sum tierzk_groth16_v13p5 tierzk_groth16_v13p6) | tee "$OUT/bin.MD5SUMS"
  md5sum "$SRC/src/tierzk_groth16_v13p5.cu" "$SRC/src/tierzk_groth16_v13p6.cu" | sed "s#$SRC/#tz/#" >> "$OUT/bin.MD5SUMS"
fi

echo "== 4. smoke tests at n = 2^20"
P5="$BIN/tierzk_groth16_v13p5"; P6="$BIN/tierzk_groth16_v13p6"; K20="$KD/bases_g1_lg20.bin"; G2="$KD/bases_g2_lg24.bin"
ON="online-greedy:18:2:b2:hf:w online-carousel:18:2:b2:hf"
sm() { local name=$1; shift; echo "-- $name"; env TZ_G2="$G2" TZ_FREE_REF=1 "$@" > "$OUT/smoke_$name.txt" 2>&1; echo "exit=$?" >> "$OUT/smoke_$name.txt"; }
online_ok() { local f="$OUT/smoke_$1.txt"
  grep -q '^exit=0' "$f" && [ "$(grep -c '^tierzk_online,.*msm_mismatch=0' "$f")" = 2 ] && [ "$(grep -c '^# ev,.*take_ms=' "$f")" = 24 ]; }
arrs() { grep '^# ev,' "$OUT/smoke_$1.txt" | grep -o 'cfg=[^,]*,proof=[0-9]*,.*arr_ms=[0-9.]*' | sed 's/,slot=[0-9]*//' | sort; }
kenv() { case "$1" in even_k*) echo "TZ_KEYVRAM_TILES=${1#even_k}" ;; block_k*) echo "TZ_KEYVRAM_TILES=block:${1#block_k}" ;; esac; }
if [ $OK = 1 ]; then
  [ -f "$K20" ] && [ -f "$G2" ] || fail "base files missing in $KD (run jobs/tz_prep.sbatch)"
  for v in 5 6; do sm "p${v}_on_k12" TZ_EVENTS=1 TZ_LAMBDA=6 TZ_NARR=12 TZ_SEED=7 TZ_NORM=1 TZ_KEYVRAM_TILES=12 "$BIN/tierzk_groth16_v13p$v" "$K20" 1 20 4 $ON; done
  online_ok p5_on_k12 && online_ok p6_on_k12 && [ "$(arrs p5_on_k12)" = "$(arrs p6_on_k12)" ] && ! grep -q '^# prefetch:\|^# v13p6' "$OUT/smoke_p6_on_k12.txt" \
    && pass "v13p6 without TZ_PREFETCH: same 12 Poisson arrivals as v13p5, both policies match the reference, no streamed prefetch" || fail "v13p6 without the switch differs from v13p5"
  for cf in even_k0 even_k16 even_k20 even_k24 block_k16 block_k22; do
    sm "p6_st2_$cf" TZ_PREFETCH=streamed TZ_EVENTS=1 TZ_LAMBDA=6 TZ_NARR=12 TZ_SEED=7 TZ_NORM=1 $(kenv $cf) "$P6" "$K20" 1 20 4 $ON
    a=$(python3 -I "$SRC/run/pfcheck.py" "$OUT/smoke_p6_st2_$cf.txt" "$cf"); echo "$a" >> "$OUT/smoke_p6_st2_$cf.txt"
    online_ok "p6_st2_$cf" && [[ "$a" == *pf_ok=1* ]] && [ "$(arrs p6_st2_$cf)" = "$(arrs p6_on_k12)" ] \
      && pass "v13p6 TZ_PREFETCH=streamed $cf: both policies match the reference, same arrivals, $a" || fail "v13p6 TZ_PREFETCH=streamed $cf ($a)"
  done
fi
echo "== RESULT: $([ $OK = 1 ] && echo PASS || echo FAIL)" | tee -a "$OUT/summary.txt"
[ $OK = 1 ]
