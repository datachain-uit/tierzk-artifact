#!/usr/bin/env bash
# E12c preparation on HPC-UIT (first step of jobs/tz_e12c.sbatch, inside the job, on the compute node): CUDA 12.9 module,
# sppark 69440fd and blst from $LAB_DATA/tz/deps (cloned on the login node, where GitHub is reachable, if the node cannot),
# build of v13p6 for the H200 (sm_90) and of the base generators, base files on /datastore ($LAB_DATA/tz/keys, kept between
# jobs) checked against the uitgpu sha256, a copy on the node's own NVMe ($TZ_LOCAL, removed when the job ends), and smoke
# tests at n = 2^20: st2 and TierZK match the reference at k = 0, 12 and 24 and the streamed prefetch reads the expected tiles.
# Writes results/<machine>/prep/<stamp>-e12c/. Exit 0 only if every check passes.
set -uo pipefail
STAMP=$(date +%Y%m%d-%H%M%S); OUT="$PWD/results/${LAB_MACHINE:-hpc}/prep/$STAMP-e12c"; mkdir -p "$OUT"
exec > >(tee -a "$OUT/prep.log") 2>&1
OK=1; fail() { echo "FAIL: $*"; echo "FAIL: $*" >> "$OUT/summary.txt"; OK=0; }
pass() { echo "PASS: $*"; echo "PASS: $*" >> "$OUT/summary.txt"; }
SRC="$PWD/tz"; BIN="${LAB_DATA:?}/tz/bin"; DEPS="$LAB_DATA/tz/deps"; KN="$LAB_DATA/tz/keys"; KL="${TZ_LOCAL:?}"
mkdir -p "$BIN" "$DEPS" "$KN" "$KL"
echo "== prep e12c $STAMP on $(hostname) job ${SLURM_JOB_ID:-none} commit $(git rev-parse HEAD 2>/dev/null) local $KL"

echo "== 1. toolchain"
set +u; type module >/dev/null 2>&1 || source /etc/profile.d/modules.sh 2>/dev/null || true
module load cuda12.9/toolkit/12.9.1; set -u
command -v nvcc >/dev/null && nvcc --version | tail -1 || fail "nvcc not found after module load cuda12.9/toolkit/12.9.1"
SPPARK="$DEPS/sppark"; BLST="$DEPS/blst"
[ -d "$SPPARK/.git" ] || git clone -q https://github.com/supranational/sppark "$SPPARK" || fail "sppark missing in $DEPS and no clone from this node"
git -C "$SPPARK" checkout -q 69440fd 2>/dev/null || fail "sppark commit 69440fd"
[ -d "$BLST/.git" ] || git clone -q https://github.com/supranational/blst "$BLST" || fail "blst missing in $DEPS and no clone from this node"
[ -f "$BLST/libblst.a" ] || (cd "$BLST" && ./build.sh >/dev/null) || fail "build blst"
{ echo "nvcc: $(nvcc --version 2>/dev/null | tail -1)"; echo "sppark: $(git -C "$SPPARK" rev-parse HEAD 2>/dev/null)"; echo "blst: $(git -C "$BLST" describe --tags --always 2>/dev/null)"
  echo "g++: $(g++ --version | head -1)"; echo "python3: $(python3 --version 2>&1)"; nvidia-smi -L; nvidia-smi --query-gpu=name,driver_version --format=csv,noheader
  echo "cpus: $(nproc)"; df -hT "$KL" "$KN" | tail -2; } > "$OUT/toolchain.txt"; cat "$OUT/toolchain.txt"

echo "== 2. build (sm_90)"
NVF="-std=c++17 -O3 -arch=sm_90 -D__ADX__ -DFEATURE_BLS12_381 -DTAKE_RESPONSIBILITY_FOR_ERROR_MESSAGE -Xcompiler -pthread -I$SPPARK -I$BLST/src -I$BLST/bindings"
if [ $OK = 1 ]; then
  nvcc $NVF "$SRC/src/tierzk_groth16_v13p6.cu" -x cu "$SPPARK/util/all_gpus.cpp" -L"$BLST" -lblst -lpthread -o "$BIN/tierzk_groth16_v13p6_sm90.new" 2> "$OUT/build_v13p6.err" \
    && mv "$BIN/tierzk_groth16_v13p6_sm90.new" "$BIN/tierzk_groth16_v13p6_sm90" && pass "build v13p6 (sm_90)" || { fail "build v13p6"; grep -i -m 20 error "$OUT/build_v13p6.err"; }
  for t in gen_bases gen_g2bases; do
    g++ -O3 -std=c++17 -I"$BLST/bindings" "$SRC/tools/$t.cpp" "$BLST/libblst.a" -o "$BIN/$t" && pass "build $t" || fail "build $t"
  done
  (cd "$BIN" && md5sum tierzk_groth16_v13p6_sm90 gen_bases gen_g2bases) | tee "$OUT/bin.MD5SUMS"
  md5sum "$SRC/src/tierzk_groth16_v13p6.cu" | sed "s#$SRC/#tz/#" >> "$OUT/bin.MD5SUMS"
fi

echo "== 3. base files on /datastore ($KN), copy on the node NVMe ($KL)"
gen() {   # gen <file> <expected bytes> g1|g2 <log2 n>
  local f="$KN/$1" want=$2 kind=$3 lg=$4 a; a=$(date +%s)
  if [ -f "$f" ] && [ "$(stat -c %s "$f")" = "$want" ]; then echo "keep $f"; return 0; fi
  echo "generate $f"
  if [ "$kind" = g1 ]; then "$BIN/gen_bases" "$lg" "$f.part"; else "$BIN/gen_g2bases" "$f.part" "$lg" 20261101; fi
  if [ -f "$f.part" ] && [ "$(stat -c %s "$f.part")" = "$want" ]; then mv "$f.part" "$f"; echo "  done in $(( $(date +%s) - a )) s"
  else rm -f "$f.part"; fail "generate $1"; fi
}
case "$(df --output=fstype "$KL" | tail -1)" in nfs*|lustre|gpfs) fail "$KL is on network storage, not on the node NVMe" ;; *) pass "$KL is on a local disk ($(df --output=source,fstype "$KL" | tail -1))" ;; esac
if [ $OK = 1 ]; then
  gen bases_g1_lg20.bin 100667392 g1 20; gen bases_g1_lg26.bin 6442455040 g1 26; gen bases_g2_lg24.bin 3221229568 g2 24
  (cd "$KN" && sha256sum bases_g1_lg20.bin bases_g1_lg26.bin bases_g2_lg24.bin) | tee "$OUT/keys.SHA256SUMS"
  for h in b426ebea:bases_g1_lg20.bin a1692043:bases_g1_lg26.bin 462c4493:bases_g2_lg24.bin; do
    grep -q "^${h%%:*}.*${h#*:}" "$OUT/keys.SHA256SUMS" && pass "${h#*:} equals the uitgpu file (${h%%:*})" || fail "${h#*:} differs from the uitgpu file (${h%%:*})"
  done
  a=$(date +%s); cp "$KN"/bases_g1_lg20.bin "$KN"/bases_g1_lg26.bin "$KN"/bases_g2_lg24.bin "$KL"/ && echo "copied to $KL in $(( $(date +%s) - a )) s"
  (cd "$KL" && sha256sum -c "$OUT/keys.SHA256SUMS" >/dev/null) && pass "node copy equals /datastore (sha256)" || fail "node copy differs"
fi

echo "== 4. smoke tests at n = 2^20 (tiles 2^18, 24-tile ring)"
P6="$BIN/tierzk_groth16_v13p6_sm90"; ON="online-greedy:18:2:b2:hf:w online-carousel:18:2:b2:hf"
if [ $OK = 1 ]; then
  for k in 0 12 24; do
    f="$OUT/smoke_st2_k$k.txt"
    env TZ_PREFETCH=streamed TZ_KEYVRAM_TILES=$k TZ_G2="$KL/bases_g2_lg24.bin" TZ_FREE_REF=1 TZ_EVENTS=1 TZ_LAMBDA=6 TZ_NARR=12 TZ_SEED=7 TZ_NORM=1 \
      "$P6" "$KL/bases_g1_lg20.bin" 1 20 4 $ON > "$f" 2>&1; echo "exit=$?" >> "$f"
    a=$(python3 -I "$SRC/run/pfcheck.py" "$f" "even_k$k")
    grep -q '^exit=0' "$f" && [ "$(grep -c '^tierzk_online,.*msm_mismatch=0' "$f")" = 2 ] && [ "$(grep -c '^# ev,' "$f")" = 24 ] && [[ "$a" == *pf_ok=1* ]] \
      && pass "smoke k=$k: st2 and TierZK match the reference, $a" || fail "smoke k=$k ($a)"
  done
fi
echo "== RESULT: $([ $OK = 1 ] && echo PASS || echo FAIL)" | tee -a "$OUT/summary.txt"
[ $OK = 1 ]
