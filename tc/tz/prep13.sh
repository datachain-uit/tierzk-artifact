#!/usr/bin/env bash
# E12b preparation on uitgpu (untimed, first step of jobs/tz_e12b.sbatch from a frozen commit): toolchain as tz/prep10.sh, build
# of v13p7 (v13p6 + cfg flag po: TierZK-PO), and smoke tests at n = 2^20 (tiles 2^18, the 24-tile ring of 2^26 with tiles 2^24):
# v13p7 without po gives the arrivals and results of v13p6 (streamed prefetch on); with po, st2, TierZK and TierZK-PO all match
# the reference at k = 0, 12 and 24, every PO proof has one ordered event, and at least one POLY ran beside the scan of another
# proof; with TZ_PO_EARLY (proofs join before their POLY ends, onto a cleared H) the PO proofs fail the reference check, so the
# check would catch a proof that joined the scan too early.
# Writes results/<machine>/prep/<stamp>-e12b/. Exit 0 only if every check passes.
set -uo pipefail
STAMP=$(date +%Y%m%d-%H%M%S); OUT="results/${LAB_MACHINE:-uitgpu}/prep/$STAMP-e12b"; mkdir -p "$OUT"
exec > >(tee -a "$OUT/prep.log") 2>&1
OK=1; fail() { echo "FAIL: $*"; echo "FAIL: $*" >> "$OUT/summary.txt"; OK=0; }
pass() { echo "PASS: $*"; echo "PASS: $*" >> "$OUT/summary.txt"; }
SRC="$PWD/tz"; BIN="${LAB_DATA:-$HOME/data/lab-data/tierzk_tc}/tz/bin"; DEPS="${LAB_DATA:-$HOME/data/lab-data/tierzk_tc}/tz/deps"
KD="$HOME/tierzk_nvme"; mkdir -p "$BIN" "$DEPS"
echo "== prep e12b $STAMP on $(hostname) job ${SLURM_JOB_ID:-none} commit $(git rev-parse HEAD 2>/dev/null)"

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


echo "== 3. build v13p6 and v13p7"
NVF="-std=c++17 -O3 -arch=sm_120 -D__ADX__ -DFEATURE_BLS12_381 -DTAKE_RESPONSIBILITY_FOR_ERROR_MESSAGE -Xcompiler -pthread -I$SPPARK -I$BLST_ROOT/src -I$BLST_ROOT/bindings"
if [ $OK = 1 ]; then
  for v in 6 7; do
    nvcc $NVF "$SRC/src/tierzk_groth16_v13p$v.cu" -x cu "$SPPARK/util/all_gpus.cpp" -L"$BLST_LIBDIR" -lblst -lpthread -o "$BIN/tierzk_groth16_v13p$v.new" 2> "$OUT/build_v13p$v.err" \
      && mv "$BIN/tierzk_groth16_v13p$v.new" "$BIN/tierzk_groth16_v13p$v" && pass "build v13p$v" || { fail "build v13p$v"; grep -i -m 20 error "$OUT/build_v13p$v.err"; }
  done
  (cd "$BIN" && md5sum tierzk_groth16_v13p6 tierzk_groth16_v13p7) | tee "$OUT/bin.MD5SUMS"
  md5sum "$SRC/src/tierzk_groth16_v13p6.cu" "$SRC/src/tierzk_groth16_v13p7.cu" | sed "s#$SRC/#tz/#" >> "$OUT/bin.MD5SUMS"
fi

echo "== 4. smoke tests at n = 2^20"
P6="$BIN/tierzk_groth16_v13p6"; P7="$BIN/tierzk_groth16_v13p7"; K20="$KD/bases_g1_lg20.bin"; G2="$KD/bases_g2_lg24.bin"
ON="online-greedy:18:2:b2:hf:w online-carousel:18:2:b2:hf"; ON3="$ON online-carousel:18:2:b2:hf:po"
sm() { local name=$1; shift; echo "-- $name"; env TZ_G2="$G2" TZ_FREE_REF=1 "$@" > "$OUT/smoke_$name.txt" 2>&1; echo "exit=$?" >> "$OUT/smoke_$name.txt"; }
online_ok() { local f="$OUT/smoke_$1.txt" np=$2 nev=$3
  grep -q '^exit=0' "$f" && [ "$(grep -c '^tierzk_online,.*msm_mismatch=0' "$f")" = "$np" ] && [ "$(grep -c '^# ev,.*take_ms=' "$f")" = "$nev" ]; }
arrs() { grep '^# ev,' "$OUT/smoke_$1.txt" | grep -v ':po,' | grep -o 'cfg=[^,]*,proof=[0-9]*,.*arr_ms=[0-9.]*' | sed 's/,slot=[0-9]*//' | sort; }
kenv() { case "$1" in even_k*) echo "TZ_KEYVRAM_TILES=${1#even_k}" ;; block_k*) echo "TZ_KEYVRAM_TILES=block:${1#block_k}" ;; esac; }
if [ $OK = 1 ]; then
  [ -f "$K20" ] && [ -f "$G2" ] || fail "base files missing in $KD (run jobs/tz_prep.sbatch)"
  for v in 6 7; do sm "p${v}_st2_k20" TZ_PREFETCH=streamed TZ_EVENTS=1 TZ_LAMBDA=6 TZ_NARR=12 TZ_SEED=7 TZ_NORM=1 TZ_KEYVRAM_TILES=20 "$BIN/tierzk_groth16_v13p$v" "$K20" 1 20 4 $ON; done
  online_ok p6_st2_k20 2 24 && online_ok p7_st2_k20 2 24 && [ "$(arrs p6_st2_k20)" = "$(arrs p7_st2_k20)" ] \
    && [[ "$(python3 -I "$SRC/run/pfcheck.py" "$OUT/smoke_p7_st2_k20.txt" even_k20)" == *pf_ok=1* ]] \
    && pass "v13p7 without po: same 12 arrivals as v13p6, st2 and TierZK match the reference, streamed prefetch as v13p6" || fail "v13p7 without po differs from v13p6"
  NOV=0
  for cf in even_k0 even_k12 even_k24; do
    sm "p7_po_$cf" TZ_PREFETCH=streamed TZ_EVENTS=1 TZ_LAMBDA=40 TZ_NARR=12 TZ_SEED=7 TZ_NORM=1 $(kenv $cf) "$P7" "$K20" 1 20 4 $ON3
    a=$(python3 -I "$SRC/run/pocheck.py" "$OUT/smoke_p7_po_$cf.txt" 12); echo "$a" >> "$OUT/smoke_p7_po_$cf.txt"
    n=$(echo "$a" | sed -n 's/.*po_overlap=\([0-9]*\).*/\1/p'); NOV=$((NOV + ${n:-0}))
    online_ok "p7_po_$cf" 3 36 && [[ "$a" == *po_ok=1* ]] \
      && pass "v13p7 po $cf: st2, TierZK and TierZK-PO match the reference, $a" || fail "v13p7 po $cf ($a)"
  done
  [ "$NOV" -gt 0 ] && pass "TierZK-PO: $NOV POLY phases ran beside the scan of another proof" || fail "TierZK-PO: no POLY overlapped the scan"
  sm p7_po_early TZ_PO_EARLY=1 TZ_EVENTS=1 TZ_LAMBDA=40 TZ_NARR=12 TZ_SEED=7 TZ_NORM=1 TZ_KEYVRAM_TILES=12 "$P7" "$K20" 1 20 4 online-carousel:18:2:b2:hf:po
  grep '^tierzk_online,.*:po,' "$OUT/smoke_p7_po_early.txt" | grep -qv 'msm_mismatch=0,' \
    && pass "negative test: with TZ_PO_EARLY the TierZK-PO proofs fail the reference check" || fail "negative test: an early join was not detected"
fi
echo "== RESULT: $([ $OK = 1 ] && echo PASS || echo FAIL)" | tee -a "$OUT/summary.txt"
[ $OK = 1 ]
