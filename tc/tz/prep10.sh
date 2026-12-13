#!/usr/bin/env bash
# E10 preparation on uitgpu (untimed, first step of jobs/tz_e10.sbatch from a frozen commit): toolchain as tz/prep.sh, build
# of v13p5 (v13p4 + TZ_ARRCV2), and smoke tests at n = 2^20 (tiles 2^18, the same 24-tile ring as 2^26 with tiles 2^24):
# v13p5 without the switch gives the arrivals and results of v13p4; with TZ_ARRCV2=4 both policies see the arrivals of
# tz/model/burst.py and match the reference. Writes results/<machine>/prep/<stamp>-e10/: prep.log, toolchain.txt,
# bin.MD5SUMS, smoke_*.txt, summary.txt. Exit 0 only if every check passes.
set -uo pipefail
STAMP=$(date +%Y%m%d-%H%M%S); OUT="results/${LAB_MACHINE:-uitgpu}/prep/$STAMP-e10"; mkdir -p "$OUT"
exec > >(tee -a "$OUT/prep.log") 2>&1
OK=1; fail() { echo "FAIL: $*"; echo "FAIL: $*" >> "$OUT/summary.txt"; OK=0; }
pass() { echo "PASS: $*"; echo "PASS: $*" >> "$OUT/summary.txt"; }
SRC="$PWD/tz"; BIN="${LAB_DATA:-$HOME/data/lab-data/tierzk_tc}/tz/bin"; DEPS="${LAB_DATA:-$HOME/data/lab-data/tierzk_tc}/tz/deps"
KD="$HOME/tierzk_nvme"; mkdir -p "$BIN" "$DEPS"
echo "== prep e10 $STAMP on $(hostname) job ${SLURM_JOB_ID:-none} commit $(git rev-parse HEAD 2>/dev/null)"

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


echo "== 3. build v13p5"
NVF="-std=c++17 -O3 -arch=sm_120 -D__ADX__ -DFEATURE_BLS12_381 -DTAKE_RESPONSIBILITY_FOR_ERROR_MESSAGE -Xcompiler -pthread -I$SPPARK -I$BLST_ROOT/src -I$BLST_ROOT/bindings"
if [ $OK = 1 ]; then
  nvcc $NVF "$SRC/src/tierzk_groth16_v13p5.cu" -x cu "$SPPARK/util/all_gpus.cpp" -L"$BLST_LIBDIR" -lblst -lpthread -o "$BIN/tierzk_groth16_v13p5.new" 2> "$OUT/build_v13p5.err" \
    && mv "$BIN/tierzk_groth16_v13p5.new" "$BIN/tierzk_groth16_v13p5" && pass "build v13p5" || { fail "build v13p5"; grep -i -m 20 error "$OUT/build_v13p5.err"; }
  (cd "$BIN" && md5sum tierzk_groth16_v13p4 tierzk_groth16_v13p5) | tee "$OUT/bin.MD5SUMS"
  md5sum "$SRC/src/tierzk_groth16_v13p4.cu" "$SRC/src/tierzk_groth16_v13p5.cu" | sed "s#$SRC/#tz/#" >> "$OUT/bin.MD5SUMS"
fi

echo "== 4. smoke tests at n = 2^20"
P4="$BIN/tierzk_groth16_v13p4"; P5="$BIN/tierzk_groth16_v13p5"; K20="$KD/bases_g1_lg20.bin"; G2="$KD/bases_g2_lg24.bin"
ON="online-greedy:18:2:b2:hf:w online-carousel:18:2:b2:hf"
sm() { local name=$1; shift; echo "-- $name"; env TZ_G2="$G2" TZ_FREE_REF=1 "$@" > "$OUT/smoke_$name.txt" 2>&1; echo "exit=$?" >> "$OUT/smoke_$name.txt"; }
online_ok() { local f="$OUT/smoke_$1.txt"
  grep -q '^exit=0' "$f" && [ "$(grep -c '^tierzk_online,.*msm_mismatch=0' "$f")" = 2 ] && [ "$(grep -c '^# ev,.*take_ms=' "$f")" = 24 ]; }
arrs() { grep '^# ev,' "$OUT/smoke_$1.txt" | grep -o 'cfg=[^,]*,proof=[0-9]*,.*arr_ms=[0-9.]*' | sed 's/,slot=[0-9]*//' | sort; }
if [ $OK = 1 ]; then
  [ -f "$K20" ] && [ -f "$G2" ] || fail "base files missing in $KD (run jobs/tz_prep.sbatch)"
  for v in 4 5; do sm "p${v}_on_k12" TZ_EVENTS=1 TZ_LAMBDA=6 TZ_NARR=12 TZ_SEED=7 TZ_NORM=1 TZ_KEYVRAM_TILES=12 "$BIN/tierzk_groth16_v13p$v" "$K20" 1 20 4 $ON; done
  online_ok p4_on_k12 && online_ok p5_on_k12 && [ "$(arrs p4_on_k12)" = "$(arrs p5_on_k12)" ] && ! grep -q '^# arrivals: h2' "$OUT/smoke_p5_on_k12.txt" \
    && pass "v13p5 without TZ_ARRCV2: same 12 Poisson arrivals as v13p4, both policies match the reference" || fail "v13p5 without the switch differs from v13p4"
  for kt in 0 24; do
    sm "p5_on_cv4_k$kt" TZ_EVENTS=1 TZ_ARRCV2=4 TZ_LAMBDA=6 TZ_NARR=12 TZ_SEED=7 TZ_NORM=1 TZ_KEYVRAM_TILES=$kt "$P5" "$K20" 1 20 4 $ON
    a=$(python3 -I "$SRC/run/arrcheck.py" "$OUT/smoke_p5_on_cv4_k$kt.txt" 6 7 4 12); echo "$a" >> "$OUT/smoke_p5_on_cv4_k$kt.txt"
    online_ok "p5_on_cv4_k$kt" && [[ "$a" == *arr_ok=1* ]] \
      && pass "v13p5 TZ_ARRCV2=4 k=$kt: both policies match the reference, arrivals equal burst.py ($a)" || fail "v13p5 TZ_ARRCV2=4 k=$kt ($a)"
  done
fi
echo "== RESULT: $([ $OK = 1 ] && echo PASS || echo FAIL)" | tee -a "$OUT/summary.txt"
[ $OK = 1 ]
