#!/bin/bash
# One stage of the post-hoc campaign P2 (see analysis_plan.md). Usage: post_job.sh <stage>
# Stages: pf | kv_off | kv_on | sb_off | sb_on | rj | fs_off_direct | fs_off_cache | fs_on_direct | fs_on_cache | lr | pack
# Reads (never writes) the main-campaign directory ~/data/work/cfinal (idle gate, VRAM sampler, params, real-circuit data).
for v in $(compgen -e | grep '^TZ_'); do unset $v; done
source $HOME/env.sh > /dev/null 2>&1
S=$1; P=$HOME/data/work/post; C=$HOME/data/work/cfinal; W=$HOME/data/work/tierzk; cd $W || exit 2
source $C/params.env; source $C/idle_gate.sh
BIN13=$W/tierzk_groth16_v13; BIN13P2=$W/tierzk_groth16_v13p2
KEY() { echo $HOME/tierzk_nvme/bases_g1_lg$1.bin; }; G2F=$HOME/tierzk_nvme/bases_g2_lg24.bin
pin_mib() { local lg=$1 T=$2 D=$3; echo $(( 96 * (1 << (lg - 20)) + (D - 1) * 96 * (1 << (T - 20)) )); }
need_pin() { local p=$(pin_mib "$@"); echo "pinned_pred_MiB=$p limit=$PIN_LIMIT_MIB"; [ $p -le $PIN_LIMIT_MIB ] || { echo "ABORT: predicted pinned memory too large"; exit 3; }; }
others() { squeue -h -t R -w "$(hostname -s)" -o '%u|%i|%b' 2>/dev/null | awk -F'|' -v me="$USER" '$1!=me && $3 ~ /gpu|shard/ {print $1":"$2}' | paste -sd, -; }
devmem() { nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | head -1 | tr -d ' '; }
newpid() { local p="" i; for i in $(seq 1 60); do p=$(pgrep -n -u $USER -x tierzk_groth16_); [ -n "$p" ] && break; sleep 0.5; done; echo $p; }
# timed process: idle gate before, NVML per-PID sampling during, other users' jobs at end (as in the main campaign)
R() { local sub=$1; shift; local name="p2_${S}_${sub}"; QUIET_S=60 idle_gate $GATE_MAXWAIT $P/idle_gate.log > /dev/null
      local st=$IDLE_STATE base=$(devmem); BIN=${BIN:-$BIN13} bash $P/run_post.sh "$name" "$@" & local rp=$!
      local pid=$(newpid); local pk="pid_not_found"; [ -n "$pid" ] && pk=$(bash $C/vram_sampler.sh $pid $P/vram_${name}.csv $base); wait $rp
      local oe=$(others); echo "$name gate=$st others_at_end=${oe:-none} $pk" | tee -a $P/gate_labels.txt; }
# kv stages hold about 58 GiB of device memory. Policy (user decision 2026-11-02): never stop our own process; only RECORD whether
# another user's GPU job or GPU process was present during the run, so that such runs are labelled shared=1 (analysed separately).
foreign() { nvidia-smi --query-compute-apps=pid --format=csv,noheader 2>/dev/null | tr -d ' ' | grep -E '^[0-9]+$' | while read q; do [ "$(ps -o user= -p $q 2>/dev/null | tr -d ' ')" != "$USER" ] && echo $q; done | paste -sd, -; }
kv_monitor() { while true; do sleep 2
    o=$(others); f=$(foreign)
    if [ -n "$o$f" ] && pgrep -u $USER -x tierzk_groth16_ > /dev/null; then echo "$(date -Is) run=$(cat $P/kv_current 2>/dev/null) other GPU user present (jobs=$o pids=$f) used_MiB=$(devmem)" >> $P/kv_shared.log; fi
  done; }
# kv_run <sub> <args...>: R (idle gate before, as every process) with the monitor running; label shared=1 if another user appeared
kv_run() { local sub=$1; shift
  echo "p2_${S}_$sub" > $P/kv_current; local n0=$(cat $P/kv_shared.log 2>/dev/null | wc -l)
  kv_monitor & local km=$!
  R "$sub" "$@"
  kill $km 2>/dev/null; wait $km 2>/dev/null
  [ "$(cat $P/kv_shared.log 2>/dev/null | wc -l)" -gt "$n0" ] && echo "p2_${S}_$sub shared=1 (another GPU user during the run; see kv_shared.log)" | tee -a $P/gate_labels.txt
  rm -f $P/kv_current; return 0; }
echo "stage=$S job=${SLURM_JOB_ID:-none} start=$(date -Is)"; nvidia-smi --query-gpu=utilization.gpu,memory.used --format=csv,noheader
case $S in pf|pack) ;; *) [ -f $P/GATE_OK ] || { echo "preflight not passed: skip"; exit 0; } ;; esac
ST26="online-greedy:24:2:b2:hf:w"; PTZ26="online-carousel:24:2:b2:hf"   # n=2^26 (main configuration): static batching (warm), TierZK
ST24="online-greedy:23:2:b2:hf:w"; PTZ24="online-carousel:23:2:b2:hf"   # n=2^24: tiles 2^23 (as TierZK in the main scaling runs)
case $S in
  pf)   # build v13p2 from the patched source with the same build script as v13; smoke-test both modes
    ok=1; [ "$(md5sum $W/tierzk_groth16_v13.cu | cut -c1-8)" = 4694bdbd ] || { echo "v13 source md5 mismatch"; ok=0; }
    [ -x $BIN13 ] || { echo "v13 binary missing"; ok=0; }
    m13=$(md5sum < $BIN13); rm -f $BIN13P2
    cp $P/tierzk_groth16_v13p2.cu $W/ && sed 's/tierzk_groth16_v13/tierzk_groth16_v13p2/g' $W/build_g16v13.sh > $W/build_g16v13p2.sh && cp $W/build_g16v13p2.sh $P/
    grep -q tierzk_groth16_v13p2 $P/build_g16v13p2.sh || { echo "could not derive build script"; ok=0; }
    grep -qE 'tierzk_groth16_v13([^p]|$)' $P/build_g16v13p2.sh && { echo "derived build script still names v13"; ok=0; }
    grep -qE '\$\{?[A-Za-z_]+\}?' $P/build_g16v13p2.sh && echo "note: build script uses variables (see build_g16v13p2.sh)"
    if [ $ok = 1 ]; then (source $HOME/env.sh; cd $W && bash $W/build_g16v13p2.sh) > $P/build_v13p2.txt 2>&1; tail -3 $P/build_v13p2.txt; fi
    [ "$(md5sum < $BIN13)" = "$m13" ] || { echo "ERROR: v13 binary changed by the build"; ok=0; }
    [ -x $BIN13P2 ] && [ $BIN13P2 -nt $W/tierzk_groth16_v13p2.cu ] || { echo "v13p2 binary missing or stale after build"; ok=0; }
    [ -x $BIN13P2 ] && md5sum $BIN13 $BIN13P2 | tee -a $P/build_v13p2.txt
    for f in $(KEY 24) $(KEY 26) $G2F $C/real_sha/keyA.bin $C/real_merkle/keyA.bin; do [ -f $f ] || { echo "missing $f"; ok=0; }; done
    if [ $ok = 1 ]; then
      TZ_G2=$G2F $BIN13P2 $(KEY 24) 1 20 4 native stream:24:2:b2:hf > $P/pf_nd_direct.txt 2>&1
      TZ_G2=$G2F TZ_NODIRECT=1 $BIN13P2 $(KEY 24) 1 20 4 native stream:24:2:b2:hf > $P/pf_nd_cache.txt 2>&1
      TZ_G2=$G2F TZ_FREE_REF=1 TZ_KEYVRAM=1 TZ_LAMBDA=2 TZ_NARR=4 TZ_SEED=1 TZ_NORM=1 $BIN13P2 $(KEY 24) 1 20 4 stream:23:2:b2:hf online-greedy:23:2:b2:hf:w online-carousel:23:2:b2:hf > $P/pf_kv.txt 2>&1
      n=$(cat $P/pf_nd_direct.txt $P/pf_nd_cache.txt $P/pf_kv.txt | grep "^tierzk_groth16" | grep -c "fails=0")
      bad=$(cat $P/pf_nd_direct.txt $P/pf_nd_cache.txt $P/pf_kv.txt | grep -v "msm_mismatch=0" | grep -cE "correct=MISMATCH|mismatch|checks_failed=[1-9]|fails=[1-9]")
      on=$(grep "^tierzk_online" $P/pf_kv.txt | grep -c "msm_mismatch=0"); kvl=$(grep -c "^# keyvram preload" $P/pf_kv.txt)
      echo "smoke: ok_lines=$n (expect 5) bad=$bad kv_online_ok=$on (expect 2) kv_preload=$kvl (expect 1)"; [ "$n" = 5 ] && [ "$bad" = 0 ] && [ "$on" = 2 ] && [ "$kvl" = 1 ] || ok=0
      rd=$(grep "^tierzk_groth16.*cfg=native" $P/pf_nd_direct.txt | grep -o 'read_med_ms=[0-9.]*' | cut -d= -f2)
      rc=$(grep "^tierzk_groth16.*cfg=native" $P/pf_nd_cache.txt | grep -o 'read_med_ms=[0-9.]*' | cut -d= -f2)
      echo "native read_med_ms direct=$rd cache=$rc"
      if python3 -c "import sys; sys.exit(0 if float('${rc:-1e9}') < 0.9*float('${rd:-0}') else 1)"; then touch $P/CACHE_OK; echo CACHE_OK
      else echo "cache mode not clearly faster: the fs_*_cache stages will be skipped (other stages run)"; fi
    fi
    [ $ok = 1 ] && touch $P/GATE_OK && echo GATE_OK || { touch $P/GATE_FAIL; echo GATE_FAIL; } ;;
  rj)   # real circuits: joins spread over the rotation (about 0.94 s at n=2^17, tiles 2^12); TierZK only (exports ring sums)
    for c in real_sha real_merkle; do Dd=$C/$c; K=$Dd/keyA.bin,$Dd/keyB1.bin,$Dd/keyL.bin,$Dd/keyH.bin
      for lam in 0.5 0.75 1 1.5 2; do for sd in 7 11 13 17 19; do
        TZ_G2=$Dd/keyB2.bin TZ_EXT=$Dd TZ_LAMBDA=$lam TZ_NARR=9 TZ_SEED=$sd TZ_NORM=1 TZ_EVENTS=1 \
          $BIN13 $K 1 20 4 native online-carousel:12:2:b2:hf > $P/${c}_j${lam}_s${sd}.txt 2>&1; echo "$c lam=$lam seed=$sd exit=$?"; done; done
      grep -h "^# ev,cfg=online-carousel" $P/${c}_j*_s*.txt | grep -o "join_tile=[0-9]*" | cut -d= -f2 | \
        awk '{c=($1<32)?"H":($1<64)?"A":($1<96)?"B1":($1<128)?"L":"B2"; n[c]++} END{for(k in n) printf "%s:%d ",k,n[k]; print ""}' | sed "s/^/$c joins per component: /"
    done ;;
  kv_off)   # key in device memory at the main configuration: n=2^26, tiles 2^24, D=2, B=2; capacity -> loads
    need_pin 26 24 2
    BIN=$BIN13P2 TZ_KEYVRAM=1 TZ_G2=$G2F TZ_FREE_REF=1 TZ_TRACE=1 kv_run x $(KEY 26) 3 20 4 stream:24:2:b1:hf stream:24:2:b2:hf
    f=$HOME/data/work/runs_post/g16_p2_${S}_x_${SLURM_JOB_ID:-local}.out
    pp=$(grep "^tierzk_groth16" $f | grep "cfg=stream:24:2:b2:hf" | grep -o "per_proof_med_ms=[0-9.]*" | cut -d= -f2)
    [ -n "$pp" ] || { echo "no stream:24:2:b2 result in $f"; exit 4; }
    python3 -c "c=1000/$pp; print(' '.join('%.4f'%(r*c) for r in (0.45,0.65,0.85)))" > $P/lambdas_kv.txt
    echo "mode=kv per_proof_med_ms=$pp lambdas=$(cat $P/lambdas_kv.txt)" | tee -a $P/capacity.txt ;;
  kv_on)    # online at rho = 0.45/0.65/0.85 of the measured key-in-VRAM capacity; 5 seeds; alternating order
    [ -f $P/lambdas_kv.txt ] || { echo "no lambdas for kv"; exit 4; }; need_pin 26 24 2
    li=0; for lam in $(cat $P/lambdas_kv.txt); do i=0
      for sd in 101 103 107 109 113; do if [ $((i % 2)) = 0 ]; then A=$ST26; Bp=$PTZ26; else A=$PTZ26; Bp=$ST26; fi; i=$((i + 1))
        BIN=$BIN13P2 TZ_KEYVRAM=1 TZ_G2=$G2F TZ_FREE_REF=1 TZ_LAMBDA=$lam TZ_NARR=50 TZ_SEED=$sd TZ_NORM=1 TZ_EVENTS=1 kv_run l${li}_s$sd $(KEY 26) 1 20 4 $A $Bp; done
      li=$((li + 1)); done ;;
  sb_off)   # larger device budget: S = 4 and 8 proof slots (about 30 and 46 GiB of device memory), n=2^26, tiles 2^24, D=2, key streamed
    need_pin 26 24 2
    BIN=$BIN13P2 TZ_G2=$G2F TZ_FREE_REF=1 TZ_TRACE=1 R x $(KEY 26) 3 20 4 stream:24:2:b4:hf stream:24:2:b8:hf
    f=$HOME/data/work/runs_post/g16_p2_${S}_x_${SLURM_JOB_ID:-local}.out; : > $P/lambdas_sb.txt
    for b in 4 8; do pp=$(grep "^tierzk_groth16" $f | grep "cfg=stream:24:2:b$b:hf," | grep -o "per_proof_med_ms=[0-9.]*" | cut -d= -f2)
      [ -n "$pp" ] || { echo "no stream:24:2:b$b result in $f"; exit 4; }
      echo "$b $(python3 -c "c=1000/$pp; print(' '.join('%.4f'%(r*c) for r in (0.45,0.65,0.85)))")" >> $P/lambdas_sb.txt
      echo "mode=sb S=$b per_proof_med_ms=$pp" | tee -a $P/capacity.txt; done; cat $P/lambdas_sb.txt ;;
  sb_on)    # online, S = 4 and 8: static batching (warm, batch up to S) vs TierZK (S slots); 100 arrivals; seeds 101/103/107; alternating order
    [ -s $P/lambdas_sb.txt ] || { echo "no lambdas for sb"; exit 4; }; need_pin 26 24 2
    while read b l0 l1 l2; do li=0; for lam in $l0 $l1 $l2; do i=0
      for sd in 101 103 107; do St="online-greedy:24:2:b$b:hf:w"; Pt="online-carousel:24:2:b$b:hf"
        if [ $((i % 2)) = 0 ]; then A=$St; Bp=$Pt; else A=$Pt; Bp=$St; fi; i=$((i + 1))
        BIN=$BIN13P2 TZ_G2=$G2F TZ_FREE_REF=1 TZ_LAMBDA=$lam TZ_NARR=100 TZ_SEED=$sd TZ_NORM=1 TZ_EVENTS=1 R S${b}_l${li}_s$sd $(KEY 26) 1 20 4 $A $Bp
      done; li=$((li + 1)); done; done < $P/lambdas_sb.txt ;;
  fs_off_direct|fs_off_cache)   # offline, n=2^24, tiles 2^23, D=2, traces for the model inputs
    mode=${S#fs_off_}; need_pin 24 23 2; [ $mode = cache ] && [ ! -f $P/CACHE_OK ] && { echo "no CACHE_OK: skip"; exit 0; }
    if [ $mode = cache ]; then export TZ_NODIRECT=1; BINX=$BIN13P2; cat $(KEY 24) $G2F > /dev/null; else BINX=$BIN13; fi
    BIN=$BINX TZ_G2=$G2F TZ_FREE_REF=1 TZ_TRACE=1 R x $(KEY 24) 5 20 4 native stream:23:2:b1:hf stream:23:2:b2:hf
    f=$HOME/data/work/runs_post/g16_p2_${S}_x_${SLURM_JOB_ID:-local}.out
    pp=$(grep "^tierzk_groth16" $f | grep "cfg=stream:23:2:b2:hf" | grep -o "per_proof_med_ms=[0-9.]*" | cut -d= -f2)
    [ -n "$pp" ] || { echo "no stream:23:2:b2 result in $f"; exit 4; }
    python3 -c "c=1000/$pp; print(' '.join('%.4f'%(r*c) for r in (0.45,0.65,0.85)))" > $P/lambdas_$mode.txt
    echo "mode=$mode per_proof_med_ms=$pp lambdas=$(cat $P/lambdas_$mode.txt)" | tee -a $P/capacity.txt ;;
  fs_on_direct|fs_on_cache)   # online at rho = 0.45/0.65/0.85 of the measured capacity of this mode; 5 seeds; alternating order
    mode=${S#fs_on_}; [ $mode = cache ] && [ ! -f $P/CACHE_OK ] && { echo "no CACHE_OK: skip"; exit 0; }
    [ -f $P/lambdas_$mode.txt ] || { echo "no lambdas for $mode"; exit 4; }; need_pin 24 23 2
    if [ $mode = cache ]; then export TZ_NODIRECT=1; BINX=$BIN13P2; cat $(KEY 24) $G2F > /dev/null; else BINX=$BIN13; fi
    li=0; for lam in $(cat $P/lambdas_$mode.txt); do i=0
      for sd in 101 103 107 109 113; do if [ $((i % 2)) = 0 ]; then A=$ST24; Bp=$PTZ24; else A=$PTZ24; Bp=$ST24; fi; i=$((i + 1))
        [ $mode = cache ] && cat $(KEY 24) $G2F > /dev/null
        BIN=$BINX TZ_G2=$G2F TZ_FREE_REF=1 TZ_LAMBDA=$lam TZ_NARR=50 TZ_SEED=$sd TZ_NORM=1 TZ_EVENTS=1 R l${li}_s$sd $(KEY 24) 1 20 4 $A $Bp; done
      li=$((li + 1)); done ;;
  lr)   # long runs at the main configuration: n=2^26, lambda=0.28, 300 arrivals, 3 seeds, alternating order
    need_pin 26 24 2; i=0
    for sd in 101 103 107; do if [ $((i % 2)) = 0 ]; then A=$ST26; Bp=$PTZ26; else A=$PTZ26; Bp=$ST26; fi; i=$((i + 1))
      TZ_G2=$G2F TZ_FREE_REF=1 TZ_LAMBDA=0.28 TZ_NARR=300 TZ_SEED=$sd TZ_NORM=1 TZ_EVENTS=1 R s$sd $(KEY 26) 1 20 4 $A $Bp; done ;;
  pack) cd $HOME/data/work && tar czf post_results.tar.gz post/*.txt post/*.md post/*.csv post/*.log post/*.sh post/*.diff post/*.cu post/MD5SUMS post/GATE_* post/CACHE_OK runs_post/g16_p2_* 2>/dev/null
    ls -la post_results.tar.gz; md5sum post_results.tar.gz ;;
  *) echo "unknown stage $S"; exit 2 ;;
esac
echo "stage=$S end=$(date -Is)"
