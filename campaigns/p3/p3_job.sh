#!/bin/bash
# One stage of campaign P3 (see analysis_plan_p3.md). Usage: p3_job.sh <stage>
# Stages (run order): pf | cb_on | c26_off | c26_on | pack
# Reads (never writes) ~/data/work/cfinal (idle gate, VRAM sampler, params). Never stops its own processes; records other GPU users.
for v in $(compgen -e | grep '^TZ_'); do unset $v; done
source $HOME/env.sh > /dev/null 2>&1
S=$1; P=$HOME/data/work/p3; C=$HOME/data/work/cfinal; W=$HOME/data/work/tierzk; cd $W || exit 2
source $C/params.env; source $C/idle_gate.sh
BIN13=$W/tierzk_groth16_v13; BIN=$W/tierzk_groth16_v13p3
KEY() { echo $HOME/tierzk_nvme/bases_g1_lg$1.bin; }; G2F=$HOME/tierzk_nvme/bases_g2_lg24.bin
pin_mib() { local lg=$1 T=$2 D=$3; echo $(( 96 * (1 << (lg - 20)) + (D - 1) * 96 * (1 << (T - 20)) )); }
need_pin() { local p=$(pin_mib "$@"); echo "pinned_pred_MiB=$p limit=$PIN_LIMIT_MIB"; [ $p -le $PIN_LIMIT_MIB ] || { echo "ABORT: predicted pinned memory too large"; exit 3; }; }
others() { squeue -h -t R -w "$(hostname -s)" -o '%u|%i|%b' 2>/dev/null | awk -F'|' -v me="$USER" '$1!=me && $3 ~ /gpu|shard/ {print $1":"$2}' | paste -sd, -; }
foreign() { nvidia-smi --query-compute-apps=pid --format=csv,noheader 2>/dev/null | tr -d ' ' | grep -E '^[0-9]+$' | while read q; do [ "$(ps -o user= -p $q 2>/dev/null | tr -d ' ')" != "$USER" ] && echo $q; done | paste -sd, -; }
devmem() { nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | head -1 | tr -d ' '; }
newpid() { local p="" i; for i in $(seq 1 60); do p=$(pgrep -n -u $USER -x tierzk_groth16_); [ -n "$p" ] && break; sleep 0.5; done; echo $p; }
monitor() { while true; do sleep 2; o=$(others); f=$(foreign)
    if [ -n "$o$f" ] && pgrep -u $USER -x tierzk_groth16_ > /dev/null; then echo "$(date -Is) run=$(cat $P/current 2>/dev/null) other GPU user (jobs=$o pids=$f) used_MiB=$(devmem)" >> $P/shared.log; fi; done; }
# timed process: idle gate before, NVML per-PID sampling and the sharing monitor during, label after (shared=1 if another user appeared)
R() { local sub=$1; shift; local name="p3_${S}_${sub}"; QUIET_S=60 idle_gate $GATE_MAXWAIT $P/idle_gate.log > /dev/null
      local st=$IDLE_STATE base=$(devmem) n0=$(cat $P/shared.log 2>/dev/null | wc -l); echo "$name" > $P/current
      monitor & local mo=$!
      BIN=$BIN bash $P/run_p3.sh "$name" "$@" & local rp=$!
      local pid=$(newpid); local pk="pid_not_found"; [ -n "$pid" ] && pk=$(bash $C/vram_sampler.sh $pid $P/vram_${name}.csv $base); wait $rp
      kill $mo 2>/dev/null; wait $mo 2>/dev/null
      local sh=""; [ "$(cat $P/shared.log 2>/dev/null | wc -l)" -gt "$n0" ] && sh=" shared=1"
      local oe=$(others); echo "$name gate=$st others_at_end=${oe:-none} $pk$sh" | tee -a $P/gate_labels.txt; }
echo "stage=$S job=${SLURM_JOB_ID:-none} start=$(date -Is)"; nvidia-smi --query-gpu=utilization.gpu,memory.used --format=csv,noheader
case $S in pf|pack) ;; *) [ -f $P/GATE_OK ] || { echo "preflight not passed: skip"; exit 0; } ;; esac
ST="online-greedy:24:2:b2:hf:w"; PTZ="online-carousel:24:2:b2:hf"; CB="online-carousel:24:2:b2:hf:cb"   # n=2^26 main configuration
SEEDS="101 103 107 109 113 127 131 137 139 149 151 157 163 167 173 179 181 191 193 197"   # first five = campaign seeds
case $S in
  pf)   # build v13p3 with the build script of v13; smoke test (2^24): cb admission correct, joins only at component boundaries
    ok=1; [ "$(md5sum $W/tierzk_groth16_v13.cu | cut -c1-8)" = 4694bdbd ] || { echo "v13 source md5 mismatch"; ok=0; }
    [ -x $BIN13 ] || { echo "v13 binary missing"; ok=0; }; m13=$(md5sum < $BIN13); rm -f $BIN
    cp $P/tierzk_groth16_v13p3.cu $W/ && sed 's/tierzk_groth16_v13/tierzk_groth16_v13p3/g' $W/build_g16v13.sh > $W/build_g16v13p3.sh && cp $W/build_g16v13p3.sh $P/
    grep -q tierzk_groth16_v13p3 $P/build_g16v13p3.sh || { echo "could not derive build script"; ok=0; }
    grep -qE 'tierzk_groth16_v13([^p]|$)' $P/build_g16v13p3.sh && { echo "derived build script still names v13"; ok=0; }
    if [ $ok = 1 ]; then (cd $W && bash $W/build_g16v13p3.sh) > $P/build_v13p3.txt 2>&1; tail -3 $P/build_v13p3.txt; fi
    [ "$(md5sum < $BIN13)" = "$m13" ] || { echo "ERROR: v13 binary changed by the build"; ok=0; }
    [ -x $BIN ] && [ $BIN -nt $W/tierzk_groth16_v13p3.cu ] || { echo "v13p3 binary missing or stale after build"; ok=0; }
    [ -x $BIN ] && md5sum $BIN13 $BIN | tee -a $P/build_v13p3.txt
    for f in $(KEY 24) $(KEY 26) $G2F; do [ -f $f ] || { echo "missing $f"; ok=0; }; done
    if [ $ok = 1 ]; then
      TZ_G2=$G2F TZ_FREE_REF=1 TZ_LAMBDA=2 TZ_NARR=8 TZ_SEED=1 TZ_NORM=1 TZ_EVENTS=1 $BIN $(KEY 24) 1 20 4 stream:23:2:b2:hf online-greedy:23:2:b2:hf:w online-carousel:23:2:b2:hf online-carousel:23:2:b2:hf:cb > $P/pf_cb.txt 2>&1
      TZ_G2=$G2F TZ_NODIRECT=1 $BIN $(KEY 24) 1 20 4 stream:23:2:b2:hf > $P/pf_cache.txt 2>&1
      n=$(cat $P/pf_cb.txt $P/pf_cache.txt | grep "^tierzk_groth16" | grep -c "fails=0")
      bad=$(cat $P/pf_cb.txt $P/pf_cache.txt | grep -v "msm_mismatch=0" | grep -cE "correct=MISMATCH|mismatch|checks_failed=[1-9]|fails=[1-9]")
      on=$(grep "^tierzk_online" $P/pf_cb.txt | grep -c "msm_mismatch=0")
      # joins of the cb policy must all be at component starts (2^24, tiles 2^23, H first: G1 components 2 tiles, G2 4 tiles -> 0,2,4,6,8)
      jb=$(grep "^# ev,cfg=online-carousel:23:2:b2:hf:cb," $P/pf_cb.txt | grep -o "join_tile=[0-9]*" | cut -d= -f2 | grep -cvE '^(0|2|4|6|8)$')
      jn=$(grep -c "^# ev,cfg=online-carousel:23:2:b2:hf:cb," $P/pf_cb.txt)
      echo "smoke: ok_lines=$n (expect 2) bad=$bad online_ok=$on (expect 3) cb_joins=$jn (expect 8) cb_joins_off_boundary=$jb (expect 0)"
      [ "$n" = 2 ] && [ "$bad" = 0 ] && [ "$on" = 3 ] && [ "$jn" = 8 ] && [ "$jb" = 0 ] || ok=0
    fi
    [ $ok = 1 ] && touch $P/GATE_OK && echo GATE_OK || { touch $P/GATE_FAIL; echo GATE_FAIL; } ;;
  cb_on)   # 3 loads x 20 seeds, three policies per process (static, TierZK, TierZK-cb) in one of six orders cycled by seed index
    need_pin 26 24 2; i=0
    for sd in $SEEDS; do case $((i % 6)) in 0) O="$ST $PTZ $CB";; 1) O="$PTZ $CB $ST";; 2) O="$CB $ST $PTZ";; 3) O="$ST $CB $PTZ";; 4) O="$PTZ $ST $CB";; 5) O="$CB $PTZ $ST";; esac; i=$((i + 1))
      li=0; for lam in 0.15 0.21 0.28; do
        TZ_G2=$G2F TZ_FREE_REF=1 TZ_LAMBDA=$lam TZ_NARR=50 TZ_SEED=$sd TZ_NORM=1 TZ_EVENTS=1 R l${li}_s$sd $(KEY 26) 1 20 4 $O
        li=$((li + 1)); done; done ;;
  c26_off) # page-cache reads at 2^26 (9 GiB of unique base files), offline capacity with traces
    need_pin 26 24 2; cat $(KEY 26) $G2F > /dev/null
    TZ_NODIRECT=1 TZ_G2=$G2F TZ_FREE_REF=1 TZ_TRACE=1 R x $(KEY 26) 3 20 4 stream:24:2:b1:hf stream:24:2:b2:hf
    f=$HOME/data/work/runs_p3/g16_p3_${S}_x_${SLURM_JOB_ID:-local}.out
    ln=$(grep "^tierzk_groth16" $f | grep "cfg=stream:24:2:b2:hf,")
    pp=$(echo "$ln" | grep -o "per_proof_med_ms=[0-9.]*" | cut -d= -f2); rd=$(echo "$ln" | grep -o "read_med_ms=[0-9.]*" | cut -d= -f2)
    [ -n "$pp" ] && echo "$ln" | grep -q "fails=0" || { echo "no valid stream:24:2:b2 result in $f"; exit 4; }
    # page cache must have worked: direct-I/O reads of one pass take about 5540 ms at 2^26 (campaign); require < 85% of that
    python3 -c "import sys; sys.exit(0 if float('$rd') < 0.85*5540 else 1)" || { echo "CACHE26 NOT EFFECTIVE: read_med_ms=$rd; c26_on skipped"; exit 4; }
    echo "cache26 read_med_ms=$rd (direct about 5540)"
    python3 -c "c=1000/$pp; print(' '.join('%.4f'%(r*c) for r in (0.45,0.65,0.85)))" > $P/lambdas_c26.txt
    echo "mode=cache26 per_proof_med_ms=$pp lambdas=$(cat $P/lambdas_c26.txt)" | tee -a $P/capacity.txt ;;
  c26_on)  # online, page-cache reads at 2^26: static vs TierZK, 3 loads x 5 campaign seeds, alternating order
    [ -s $P/lambdas_c26.txt ] || { echo "no lambdas for c26"; exit 4; }; need_pin 26 24 2
    li=0; for lam in $(cat $P/lambdas_c26.txt); do i=0
      for sd in 101 103 107 109 113; do if [ $((i % 2)) = 0 ]; then A=$ST; Bp=$PTZ; else A=$PTZ; Bp=$ST; fi; i=$((i + 1))
        cat $(KEY 26) $G2F > /dev/null
        TZ_NODIRECT=1 TZ_G2=$G2F TZ_FREE_REF=1 TZ_LAMBDA=$lam TZ_NARR=50 TZ_SEED=$sd TZ_NORM=1 TZ_EVENTS=1 R l${li}_s$sd $(KEY 26) 1 20 4 $A $Bp
      done; li=$((li + 1)); done ;;
  pack) cd $HOME/data/work && tar czf p3_results.tar.gz p3/*.txt p3/*.md p3/*.csv p3/*.log p3/*.sh p3/*.diff p3/*.cu p3/*.py p3/MD5SUMS p3/GATE_* runs_p3/g16_p3_* 2>/dev/null
    ls -la p3_results.tar.gz; md5sum p3_results.tar.gz ;;
  *) echo "unknown stage $S"; exit 2 ;;
esac
echo "stage=$S end=$(date -Is)"
