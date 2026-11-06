#!/bin/bash
# One stage of campaign P4 (see analysis_plan_p4.md): do repeated base points change the measured MSM time?
# Usage: p4_job.sh <stage>     Stages (run order): gen | pf | m24 | m26 | pack
# Uses the unchanged P3 binary tierzk_groth16_v13p3 (md5 ac11cb1c); the all-distinct G1 files are written by gen_g1distinct.cpp (this bundle). Reads (never writes) ~/data/work/cfinal. Never stops its own processes.
for v in $(compgen -e | grep '^TZ_'); do unset $v; done
source $HOME/env.sh > /dev/null 2>&1
S=$1; P=$HOME/data/work/p4; C=$HOME/data/work/cfinal; W=$HOME/data/work/tierzk; cd $W || exit 2
source $C/params.env; source $C/idle_gate.sh
BIN=$W/tierzk_groth16_v13p3; G2F=$HOME/tierzk_nvme/bases_g2_lg24.bin
REP24=$HOME/tierzk_nvme/bases_g1_lg24.bin; REP26=$HOME/tierzk_nvme/bases_g1_lg26.bin          # 2^14 distinct points, repeated (k=16384, seed 1)
DIS24=$HOME/tierzk_nvme/bases_g1_lg24_dist.bin; DIS26=$HOME/data/tierzk_bases/bases_g1_lg26_dist.bin   # all points distinct (gen_g1distinct, seed 3)
size_ok() { [ -f $1 ] && [ "$(stat -c %s $1)" = "$((4096 + (1 << $2) * 96))" ]; }
others() { squeue -h -t R -w "$(hostname -s)" -o '%u|%i|%b' 2>/dev/null | awk -F'|' -v me="$USER" '$1!=me && $3 ~ /gpu|shard/ {print $1":"$2}' | paste -sd, -; }
foreign() { nvidia-smi --query-compute-apps=pid --format=csv,noheader 2>/dev/null | tr -d ' ' | grep -E '^[0-9]+$' | while read q; do [ "$(ps -o user= -p $q 2>/dev/null | tr -d ' ')" != "$USER" ] && echo $q; done | paste -sd, -; }
devmem() { nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | head -1 | tr -d ' '; }
newpid() { local p="" i; for i in $(seq 1 60); do p=$(pgrep -n -u $USER -x tierzk_groth16_); [ -n "$p" ] && break; sleep 0.5; done; echo $p; }
monitor() { while true; do sleep 2; o=$(others); f=$(foreign)
    if [ -n "$o$f" ] && pgrep -u $USER -x tierzk_groth16_ > /dev/null; then echo "$(date -Is) run=$(cat $P/current 2>/dev/null) other GPU user present (jobs=${o:+yes} pids=${f:+yes}) used_MiB=$(devmem)" >> $P/shared.log; fi; done; }
# timed process: idle gate before, NVML per-PID sampling and the sharing monitor during, label after (shared=1 if another user appeared)
R() { local sub=$1; shift; local name="p4_${S}_${sub}"; QUIET_S=60 idle_gate $GATE_MAXWAIT $P/idle_gate.log > /dev/null
      local st=$IDLE_STATE base=$(devmem) n0=$(cat $P/shared.log 2>/dev/null | wc -l); echo "$name" > $P/current
      monitor & local mo=$!
      BIN=$BIN bash $P/run_p4.sh "$name" "$@" & local rp=$!
      local pid=$(newpid); local pk="pid_not_found"; [ -n "$pid" ] && pk=$(bash $C/vram_sampler.sh $pid $P/vram_${name}.csv $base); wait $rp
      kill $mo 2>/dev/null; wait $mo 2>/dev/null
      local sh=""; [ "$(cat $P/shared.log 2>/dev/null | wc -l)" -gt "$n0" ] && sh=" shared=1"
      echo "$name gate=$st $pk$sh" | tee -a $P/gate_labels.txt; }
WL() { case $1 in rnd) echo "0 20";; sha) echo "1 42";; pos) echo "0 100";; esac; }   # <binary witness?> <rho %>, as in the main campaign
echo "stage=$S job=${SLURM_JOB_ID:-none} start=$(date -Is)"
case $S in pf) [ -f $P/GEN_OK ] || { echo "generation not completed: GATE_FAIL"; touch $P/GATE_FAIL; exit 0; } ;; esac
case $S in m24|m26) [ -f $P/GATE_OK ] || { echo "preflight not passed: skip"; exit 0; } ;; esac
case $S in
  gen)   # CPU only: build gen_g1distinct (bundle source) and write the two all-distinct G1 files (P_i = S + i*Q; about 1.5 min for 2^26)
    BLST_ROOT=$(dirname $(dirname $(find $HOME/data/.cargo/registry/src -name blst.h | sort | tail -1)))
    BLST_LIBDIR=$(dirname $(ls $HOME/data/target/release/build/blst-*/out/libblst.a | head -1))
    echo "blst headers: $BLST_ROOT; library: $BLST_LIBDIR" | tee $P/build_gen.txt
    g++ -O3 -std=c++17 -I$BLST_ROOT/bindings $P/gen_g1distinct.cpp -L$BLST_LIBDIR -lblst -o $P/gen_g1distinct || exit 3
    md5sum $P/gen_g1distinct.cpp $P/gen_g1distinct | tee -a $P/build_gen.txt
    mkdir -p $(dirname $DIS26)
    size_ok $DIS24 24 || $P/gen_g1distinct $DIS24 24 3 | tee -a $P/gen.log
    size_ok $DIS26 26 || $P/gen_g1distinct $DIS26 26 3 | tee -a $P/gen.log
    ls -la $DIS24 $DIS26 | tee -a $P/gen.log; du -sh $HOME 2>/dev/null | tee -a $P/gen.log
    size_ok $DIS24 24 && size_ok $DIS26 26 && touch $P/GEN_OK && echo GEN_OK || echo GEN_FAIL ;;
  pf)    # binary unchanged; headers as expected; one short correctness run per new file
    ok=1; [ "$(md5sum $BIN | cut -c1-8)" = ac11cb1c ] || { echo "v13p3 binary md5 mismatch"; ok=0; }
    for f in $REP24 $REP26 $DIS24 $DIS26 $G2F; do [ -f $f ] || { echo "missing $f"; ok=0; }; done
    for f in $REP24 $REP26 $DIS24 $DIS26; do echo "$(basename $f) $(od -A n -t u8 -j 8 -N 24 $f | xargs)"; done | tee $P/headers.txt
    grep -qx "bases_g1_lg24_dist.bin 16777216 16777216 3" $P/headers.txt && grep -qx "bases_g1_lg26_dist.bin 67108864 67108864 3" $P/headers.txt && size_ok $DIS24 24 && size_ok $DIS26 26 && size_ok $REP24 24 && size_ok $REP26 26 && grep -qx "bases_g1_lg24.bin 16777216 16384 1" $P/headers.txt && grep -qx "bases_g1_lg26.bin 67108864 16384 1" $P/headers.txt || { echo "unexpected headers"; ok=0; }
    if [ $ok = 1 ]; then
      TZ_G2=$G2F $BIN $DIS24 1 20 4 native stream:23:2:b2:hf > $P/pf_24.txt 2>&1; echo "pf_24 exit=$?"
      n=$(grep "^tierzk_groth16" $P/pf_24.txt | grep -c "fails=0"); bad=$(grep -cE "correct=MISMATCH|checks_failed=[1-9]|fails=[1-9]" $P/pf_24.txt)
      echo "smoke: ok_lines=$n (expect 2) bad=$bad"; [ "$n" = 2 ] && [ "$bad" = 0 ] || ok=0
    fi
    [ $ok = 1 ] && touch $P/GATE_OK && echo GATE_OK || { touch $P/GATE_FAIL; echo GATE_FAIL; } ;;
  m24)   # n=2^24, both files on NVMe: per workload four processes in the order repeated, distinct, distinct, repeated
    for w in rnd sha pos; do set -- $(WL $w); wb=$1; rho=$2; unset TZ_WBIN; [ $wb = 1 ] && export TZ_WBIN=1
      i=0; for f in $REP24 $DIS24 $DIS24 $REP24; do i=$((i + 1)); t=rep; [ $f = $DIS24 ] && t=dis
        TZ_G2=$G2F R ${w}_${t}_$i $f 5 $rho 4 native stream:23:2:b1:hf stream:23:2:b2:hf; done; done ;;
  m26)   # n=2^26: repeated file on NVMe, distinct file on HDD (quota); the comparison is the GPU MSM time, which does not include reads
    for w in rnd sha pos; do set -- $(WL $w); wb=$1; rho=$2; unset TZ_WBIN; [ $wb = 1 ] && export TZ_WBIN=1
      i=0; for f in $REP26 $DIS26 $DIS26 $REP26; do i=$((i + 1)); t=rep; [ $f = $DIS26 ] && t=dis
        TZ_G2=$G2F R ${w}_${t}_$i $f 3 $rho 4 native stream:24:2:b2:hf; done; done ;;
  pack) cd $HOME/data/work && tar czf p4_results.tar.gz p4/*.txt p4/*.md p4/*.csv p4/*.log p4/*.sh p4/*.py p4/*.cpp p4/MD5SUMS p4/GATE_* p4/GEN_* runs_p4/g16_p4_* 2>/dev/null
    ls -la p4_results.tar.gz; md5sum p4_results.tar.gz ;;
  *) echo "unknown stage $S"; exit 2 ;;
esac
echo "stage=$S end=$(date -Is)"
