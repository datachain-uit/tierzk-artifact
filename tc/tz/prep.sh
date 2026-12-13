#!/usr/bin/env bash
# E7/E8 preparation on uitgpu (untimed, run by jobs/tz_prep.sbatch from a frozen commit): storage and quota, toolchain,
# build of v13p3, v13p4 and the key generators, base files on the home NVMe (regenerated when missing, never through a
# link to /data), and smoke tests of v13p4 at n = 2^20 (tiles 2^18, the same 24-tile ring as 2^26 with tiles 2^24).
# Writes results/<machine>/prep/<stamp>/: prep.log, toolchain.txt, bin.MD5SUMS, keys.SHA256SUMS, smoke_*.txt, summary.txt.
set -uo pipefail
STAMP=$(date +%Y%m%d-%H%M%S); OUT="results/${LAB_MACHINE:-uitgpu}/prep/$STAMP"; mkdir -p "$OUT"
exec > >(tee -a "$OUT/prep.log") 2>&1
OK=1; fail() { echo "FAIL: $*"; echo "FAIL: $*" >> "$OUT/summary.txt"; OK=0; }
pass() { echo "PASS: $*"; echo "PASS: $*" >> "$OUT/summary.txt"; }
SRC="$PWD/tz"; BIN="${LAB_DATA:-$HOME/data/lab-data/tierzk_tc}/tz/bin"; DEPS="${LAB_DATA:-$HOME/data/lab-data/tierzk_tc}/tz/deps"
KD="$HOME/tierzk_nvme"; mkdir -p "$BIN" "$DEPS"
echo "== prep $STAMP on $(hostname) job ${SLURM_JOB_ID:-none} commit $(git rev-parse HEAD 2>/dev/null)"

echo "== 1. storage and quota"
quota -s 2>/dev/null || echo "(quota: not available)"
df -h "$HOME" /local "$BIN" 2>/dev/null
ls -la "$HOME" | grep -i -E 'tierzk|data|env.sh' || true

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

echo "== 3. build"
NVF="-std=c++17 -O3 -arch=sm_120 -D__ADX__ -DFEATURE_BLS12_381 -DTAKE_RESPONSIBILITY_FOR_ERROR_MESSAGE -Xcompiler -pthread -I$SPPARK -I$BLST_ROOT/src -I$BLST_ROOT/bindings"
if [ $OK = 1 ]; then
  for v in v13p3 v13p4; do
    nvcc $NVF "$SRC/src/tierzk_groth16_$v.cu" -x cu "$SPPARK/util/all_gpus.cpp" -L"$BLST_LIBDIR" -lblst -lpthread -o "$BIN/tierzk_groth16_$v" 2> "$OUT/build_$v.err" \
      && pass "build $v" || { fail "build $v"; grep -i -m 20 error "$OUT/build_$v.err"; }
  done
  for t in gen_bases gen_g2bases; do
    g++ -O3 -std=c++17 -I"$BLST_ROOT/bindings" "$SRC/tools/$t.cpp" "$BLST_LIBDIR/libblst.a" -o "$BIN/$t" && pass "build $t" || fail "build $t"
  done
  (cd "$BIN" && md5sum tierzk_groth16_v13p3 tierzk_groth16_v13p4 gen_bases gen_g2bases) | tee "$OUT/bin.MD5SUMS"
  md5sum "$SRC"/src/*.cu "$SRC"/tools/*.cpp | sed "s#$SRC/#tz/#" >> "$OUT/bin.MD5SUMS"
fi

echo "== 4. base files on the home NVMe ($KD)"
if [ -L "$KD" ]; then echo "$KD is a link to $(readlink -f "$KD"): moved aside, a real folder is made"; mv "$KD" "$KD.link-$STAMP"; fi
mkdir -p "$KD"
[ "$(stat -c %d "$KD")" = "$(stat -c %d /local)" ] && pass "$KD is on the /local NVMe" || fail "$KD is not on the /local NVMe ($(df "$KD" | tail -1))"
gen() {   # gen <file> <expected bytes> g1|g2 <log2 n>: regenerate when missing or of the wrong size
  local f="$KD/$1" want=$2 kind=$3 lg=$4 a; a=$(date +%s)
  if [ -f "$f" ] && [ "$(stat -c %s "$f")" = "$want" ]; then echo "keep $f"; return 0; fi
  echo "generate $f"
  if [ "$kind" = g1 ]; then "$BIN/gen_bases" "$lg" "$f.part"; else "$BIN/gen_g2bases" "$f.part" "$lg" 20261101; fi
  if [ -f "$f.part" ] && [ "$(stat -c %s "$f.part")" = "$want" ]; then mv "$f.part" "$f"; echo "  done in $(( $(date +%s) - a )) s"
  else rm -f "$f.part"; fail "generate $1 (quota or disk?)"; fi
}
if [ $OK = 1 ]; then
  gen bases_g1_lg20.bin 100667392 g1 20
  gen bases_g1_lg26.bin 6442455040 g1 26
  gen bases_g2_lg24.bin 3221229568 g2 24
  (cd "$KD" && sha256sum bases_g1_lg20.bin bases_g1_lg26.bin bases_g2_lg24.bin) | tee "$OUT/keys.SHA256SUMS"
  grep -q '^b426ebea.*bases_g1_lg20.bin' "$OUT/keys.SHA256SUMS" && pass "lg20 equals the 2026-11-27 regeneration (b426ebea)" || fail "lg20 sha256 differs from b426ebea"
  grep -q '^462c4493.*bases_g2_lg24.bin' "$OUT/keys.SHA256SUMS" && pass "g2_lg24 equals the campaign file (462c4493)" || fail "g2_lg24 sha256 differs from 462c4493"
  quota -s 2>/dev/null | tail -2 || true
fi

echo "== 5. smoke tests of v13p4 at n = 2^20 (tiles 2^18, 24-tile ring)"
P3="$BIN/tierzk_groth16_v13p3"; P4="$BIN/tierzk_groth16_v13p4"; K20="$KD/bases_g1_lg20.bin"; G2="$KD/bases_g2_lg24.bin"
OFF="stream:18:2:b1:hf stream:18:2:b2:hf"; ON="online-greedy:18:2:b2:hf:w online-carousel:18:2:b2:hf"
sm() { local name=$1; shift; echo "-- $name"; env TZ_G2="$G2" TZ_FREE_REF=1 "$@" > "$OUT/smoke_$name.txt" 2>&1; echo "exit=$?" >> "$OUT/smoke_$name.txt"; }
offline_ok() { local f="$OUT/smoke_$1.txt"
  grep -q '^exit=0' "$f" && grep -q 'checks_failed=0' "$f" && ! grep '^# warmup' "$f" | grep -qv 'correct=OK' \
    && [ "$(grep -c '^tierzk_groth16,' "$f")" = 2 ] && ! grep '^tierzk_groth16,' "$f" | grep -qv 'fails=0'; }
if [ $OK = 1 ]; then
  sm p3_off "$P3" "$K20" 2 20 4 $OFF;  offline_ok p3_off && pass "v13p3 offline correct" || fail "v13p3 offline"
  sm p4_off "$P4" "$K20" 2 20 4 $OFF;  offline_ok p4_off && pass "v13p4 without switch offline correct" || fail "v13p4 without switch"
  for kt in 0 12 24 block:16; do n=${kt/block:/b}; k=${kt#block:}
    sm "p4_off_k$n" TZ_TRACE=1 TZ_KEYVRAM_TILES=$kt "$P4" "$K20" 2 20 4 $OFF
    r1=$(grep -c ' res=1$' "$OUT/smoke_p4_off_k$n.txt"); pre=$(grep -o 'tiles=[0-9]* of=24 placement=[a-z]*' "$OUT/smoke_p4_off_k$n.txt")
    offline_ok "p4_off_k$n" && [ "$r1" = $((6 * k)) ] && pass "v13p4 k=$kt correct, $r1 resident tile visits in 6 passes, preload $pre" \
      || fail "v13p4 k=$kt (resident visits $r1, expected $((6 * k)); preload '$pre')"
  done
  sm p4_off_kvall TZ_KEYVRAM=1 "$P4" "$K20" 2 20 4 $OFF
  offline_ok p4_off_kvall && grep -q 'tiles=24 of=24' "$OUT/smoke_p4_off_kvall.txt" && pass "v13p4 TZ_KEYVRAM=1 holds all 24 tiles, correct" || fail "v13p4 TZ_KEYVRAM=1"
  for kt in 12 block:16; do n=${kt/block:/b}
    sm "p4_on_k$n" TZ_EVENTS=1 TZ_LAMBDA=6 TZ_NARR=12 TZ_SEED=7 TZ_NORM=1 TZ_KEYVRAM_TILES=$kt "$P4" "$K20" 1 20 4 $ON
    f="$OUT/smoke_p4_on_k$n.txt"
    grep -q '^exit=0' "$f" && [ "$(grep -c '^tierzk_online,.*msm_mismatch=0' "$f")" = 2 ] && [ "$(grep -c '^# ev,.*take_ms=' "$f")" = 24 ] \
      && pass "v13p4 online k=$kt: both policies match the reference, 24 event lines with take_ms" || fail "v13p4 online k=$kt"
  done
  sm p4_neg TZ_CORRUPT_MSM=1 TZ_KEYVRAM_TILES=12 "$P4" "$K20" 1 20 4 stream:18:2:b1:hf
  grep -q 'correct=MISMATCH' "$OUT/smoke_p4_neg.txt" && pass "negative test: a corrupted MSM is detected" || fail "negative test did not report MISMATCH"
fi
echo "== RESULT: $([ $OK = 1 ] && echo PASS || echo FAIL)" | tee -a "$OUT/summary.txt"
[ $OK = 1 ]
