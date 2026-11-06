#!/bin/bash
# One stage of the final campaign C-final. Binary tierzk_groth16_v13 (frozen source md5 checked by cfinal_run_all.sh).
# Usage: cfinal_job.sh <stage>
# Stages: preflight | vram | off_scale_<24|25|26> | off_pareto_<T>_<D> | real_sha | real_merkle | on_<wl>_<load index 0|1|2> | pack <A|B>
for v in $(compgen -e | grep '^TZ_'); do unset $v; done   # no TZ_* switch may leak in from the submitting shell (the binary tests presence only)
S=$1; C=$HOME/data/work/cfinal; W=$HOME/data/work/tierzk; cd $W || exit 2; source $C/params.env; source $C/idle_gate.sh
KEY() { echo $HOME/tierzk_nvme/bases_g1_lg$1.bin; }; G2F=$HOME/tierzk_nvme/bases_g2_lg24.bin
WL() { case $1 in rnd) echo "0 20";; sha) echo "1 42";; pos) echo "0 100";; esac; }   # -> <binary witness?> <rho %>  (as C1-C3)
pin_mib() { local lg=$1 T=$2 D=$3; echo $(( 96 * (1 << (lg - 20)) + (D - 1) * 96 * (1 << (T - 20)) )); }   # per PROCESS: native buffer N*96 B + (maxD-1) buffers of the largest tile (T = max lgT, D = max depth over its cfgs)
need_pin() { local p=$(pin_mib "$@"); echo "pinned_pred_MiB=$p limit=$PIN_LIMIT_MIB"; [ $p -le $PIN_LIMIT_MIB ] || { echo "ABORT: predicted pinned memory too large"; exit 3; }; }
others() { squeue -h -t R -w "$(hostname -s)" -o '%u|%i|%b' 2>/dev/null | awk -F'|' -v me="$USER" '$1!=me && $3 ~ /gpu|shard/ {print $1":"$2}' | paste -sd, -; }
devmem() { nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits | head -1 | tr -d ' '; }
newpid() { local p="" i; for i in $(seq 1 60); do p=$(pgrep -n -u $USER -x tierzk_groth16_); [ -n "$p" ] && break; sleep 0.5; done; echo $p; }
# Every timed process: idle gate before it; NVML per-PID memory sampled during it (baseline taken BEFORE launch); other users' jobs
# recorded again at its end. One line per process in gate_labels.txt: name, gate state at start, other jobs at end, VRAM peak.
R() { local sub=$1; shift; local name="cf_${S}_${sub}"; QUIET_S=60 idle_gate $GATE_MAXWAIT $C/idle_gate.log > /dev/null
      local st=$IDLE_STATE base=$(devmem); bash run_g16c4.sh "$name" "$@" & local rp=$!
      local pid=$(newpid); local pk="pid_not_found"; [ -n "$pid" ] && pk=$(bash $C/vram_sampler.sh $pid $C/vram_${name}.csv $base); wait $rp
      local oe=$(others); echo "$name gate=$st others_at_end=${oe:-none} $pk" | tee -a $C/gate_labels.txt; }
X() { ./tierzk_groth16_v13 "$@"; }
case $S in preflight|vram|pack) SF=$S_MAX ;;
  *) if [ -f $C/S_FINAL ]; then SF=$(cat $C/S_FINAL); else SF=2; echo "S_FINAL missing -> S=2 (pre-declared failure rule)"; echo 2 > $C/S_FINAL; fi ;; esac
if [ "$SF" = 2 ]; then T=$TILE_S2; D=$DEPTH_S2; LAMBDAS=$LAMBDAS_S2; else T=$TILE_S3; D=$DEPTH_S3; LAMBDAS=$LAMBDAS_S3; fi
echo "stage=$S job=${SLURM_JOB_ID:-none} S=$SF T=$T D=$D start=$(date -Is)"
nvidia-smi --query-gpu=utilization.gpu,memory.used --format=csv,noheader; squeue -h -o '%i %u %T %b' | head
case $S in preflight|pack) ;; *) [ -f $C/GATE_OK ] || { echo "preflight not passed: skip"; exit 0; } ;; esac
case $S in
  preflight)   # cheap checks; any failure -> GATE_FAIL and every other stage is skipped
    rm -f $C/GATE_OK $C/GATE_FAIL; ok=1
    [ -x tierzk_groth16_v13 ] && [ tierzk_groth16_v13 -nt tierzk_groth16_v13.cu ] || { echo "v13 binary missing or older than its source"; ok=0; }
    [ -f run_g16c4.sh ] || { echo "run_g16c4.sh missing"; ok=0; }
    [ "$(stat -c %s $G2F 2>/dev/null)" = "$((4096 + 192 * 16777216))" ] || { echo "G2 file missing/size"; ok=0; }
    for lg in 24 25 26; do [ -f $(KEY $lg) ] || { echo "key lg$lg missing"; ok=0; }; done
    for td in "$TILE_S3 $DEPTH_S3" "$TILE_S2 $DEPTH_S2" "26 2"; do set -- $td; p=$(pin_mib 26 $1 $2); echo "lg26 T=$1 D=$2 pinned_pred_MiB=$p"; [ $p -le $PIN_LIMIT_MIB ] || ok=0; done
    if [ $ok = 1 ]; then   # correctness smoke at 2^22 with G2: every path used in C-final + negative test
      K22=$HOME/tierzk_nvme/bases_g1_lg22_k22.bin; t=20; d=$DEPTH_S3
      TZ_G2=$G2F X $K22 1 20 4 native stream:$t:$d:b1:hf stream:22:2:b3:hf stream:$t:$d:b3:hf > $C/pf_off.txt 2>&1
      TZ_G2=$G2F TZ_WBIN=1 X $K22 1 42 4 native stream:$t:$d:b3:hf > $C/pf_bin.txt 2>&1
      TZ_G2=$G2F TZ_CORRUPT_MSM=1 X $K22 1 20 4 native stream:$t:$d:b3:hf > $C/pf_neg.txt 2>&1
      TZ_G2=$G2F TZ_LAMBDA=4 TZ_NARR=12 TZ_SEED=5 TZ_NORM=1 TZ_EVENTS=1 TZ_FREE_REF=1 X $K22 1 20 4 online-greedy:$t:$d:b1:hf:w online-greedy:$t:$d:b3:hf:w online-carousel:$t:$d:b3:hf > $C/pf_on.txt 2>&1
      no=$(grep "^tierzk_groth16" $C/pf_off.txt $C/pf_bin.txt | grep -c "fails=0"); nn=$(grep -c "correct=MISMATCH" $C/pf_neg.txt)
      nonl=$(grep "^tierzk_online" $C/pf_on.txt | grep -c "msm_mismatch=0"); bad=$(cat $C/pf_off.txt $C/pf_bin.txt $C/pf_on.txt | grep -cE "correct=MISMATCH|full-check mismatch|identity mismatch|msm_mismatch=[1-9]|checks_failed=[1-9]")
      echo "smoke: offline_ok=$no/6 neg_detected=$nn online_ok=$nonl/3 bad=$bad"
      [ "$no" = 6 ] && [ "$nn" -ge 1 ] && [ "$nonl" = 3 ] && [ "$bad" = 0 ] || ok=0
    fi
    [ $ok = 1 ] && { touch $C/GATE_OK; echo GATE_OK; } || { touch $C/GATE_FAIL; echo GATE_FAIL; } ;;
  vram)   # Pre-declared rule: S=3 iff, with the S=3 configuration, BOTH online policies have an NVML per-process peak during the online
          # phase (samples after the '# TZ_FREE_REF' line) < VRAM_LIMIT_MIB and per-process memory is reported (pid_mem=ok); else S=2.
          # The S=2 configuration is measured too (reported, not used by the rule).
    worst=0
    for spec in "3 $TILE_S3 $DEPTH_S3 g" "3 $TILE_S3 $DEPTH_S3 c" "2 $TILE_S2 $DEPTH_S2 g" "2 $TILE_S2 $DEPTH_S2 c"; do
      set -- $spec; s=$1; tt=$2; dd=$3; [ $4 = g ] && cfg=online-greedy:$tt:$dd:b$s:hf:w || cfg=online-carousel:$tt:$dd:b$s:hf
      need_pin 26 $tt $dd; QUIET_S=60 idle_gate $GATE_MAXWAIT $C/idle_gate.log > /dev/null; f=$C/vram_S${s}_$(echo $cfg | tr ':' '_'); base=$(devmem)
      ( TZ_G2=$G2F TZ_FREE_REF=1 TZ_LAMBDA=0.3 TZ_NARR=12 TZ_SEED=3 TZ_NORM=1 stdbuf -oL ./tierzk_groth16_v13 $(KEY 26) 1 20 4 $cfg 2>&1 \
          | while IFS= read -r l; do echo "$(date +%s) $l"; done > $f.out ) &
      pid=$(newpid); [ -n "$pid" ] && bash $C/vram_sampler.sh $pid $f.csv $base > $f.peak; wait
      tf=$(awk '/TZ_FREE_REF/{print $1; exit}' $f.out); na=$(grep -c "pid_mem=na" $f.peak 2>/dev/null)
      pk=$(awk -F, -v t=${tf:-0} 'NR>1 && $1>t+1 && $2>m {m=$2} END{print m+0}' $f.csv 2>/dev/null); ns=$(awk -F, -v t=${tf:-0} 'NR>1 && $1>t+1' $f.csv 2>/dev/null | wc -l)
      ok=1; [ -n "$pid" ] && [ -n "$tf" ] && [ "$ns" -ge 5 ] && [ "${pk:-0}" -gt 0 ] && [ "$na" = 0 ] || ok=0
      echo "S=$s $cfg online_peak_pid_MiB=${pk:-0} samples=$ns measured=$ok gate=$IDLE_STATE $(cat $f.peak 2>/dev/null)" | tee -a $C/vram_summary.txt
      if [ $s = 3 ]; then [ $ok = 1 ] || pk=$VRAM_LIMIT_MIB; [ $pk -gt $worst ] && worst=$pk; fi
    done
    [ $worst -lt $VRAM_LIMIT_MIB ] && echo 3 > $C/S_FINAL || echo 2 > $C/S_FINAL; echo "S_FINAL=$(cat $C/S_FINAL) (worst S=3 online peak=$worst MiB)" | tee -a $C/vram_summary.txt ;;
  off_scale_*) lg=${S#off_scale_}; t=$((T < lg ? T : lg - 1))
    # Process 1: Native (one proof, whole key) | Single-proof (tiled streaming, B=1; cold, the offline counterpart of the online
    # single-proof policy) | TierZK (tile, D, B=S). Process 2: bellperson-style (whole-component buffers, D=2, B=S); separate because
    # the binary pins (maxD-1) buffers of the LARGEST tile of a process (mixing caused the job-156 OOM). Native runs in both as the
    # in-process reference. 5 repetitions each.
    need_pin $lg $t $D; need_pin $lg $lg 2
    for w in rnd sha pos; do set -- $(WL $w); wb=$1; rho=$2; [ $wb = 1 ] && export TZ_WBIN=1 || unset TZ_WBIN
      TZ_G2=$G2F TZ_FREE_REF=1 R ${w}_t $(KEY $lg) 5 $rho 4 native stream:$t:$D:b1:hf stream:$t:$D:b$SF:hf
      TZ_G2=$G2F TZ_FREE_REF=1 R ${w}_b $(KEY $lg) 5 $rho 4 native stream:$lg:2:b$SF:hf; done; unset TZ_WBIN ;;
  off_pareto_*) t=$(echo $S | cut -d_ -f3); d=$(echo $S | cut -d_ -f4); need_pin 26 $t $d   # 2^26, rnd: pinned memory vs time
    TZ_G2=$G2F TZ_FREE_REF=1 R x $(KEY 26) 3 20 4 native stream:$t:$d:b1:hf stream:$t:$d:b2:hf stream:$t:$d:b3:hf ;;
  real_sha|real_merkle)   # real circuit (n=2^17) + real proving key incl. B2; proofs assembled/verified by zkreal afterwards.
    # Ring sums are exported only by the carousel path (v13); the other paths are compared with the native reference in the harness.
    Dd=$C/$S; K=$Dd/keyA.bin,$Dd/keyB1.bin,$Dd/keyL.bin,$Dd/keyH.bin
    TZ_G2=$Dd/keyB2.bin TZ_EXT=$Dd X $K 2 20 4 native stream:12:$D:b1:hf stream:17:2:b$SF:hf stream:12:$D:b$SF:hf > $C/${S}_off.txt 2>&1; echo "off exit=$?"
    for sd in 7 11 13; do TZ_G2=$Dd/keyB2.bin TZ_EXT=$Dd TZ_LAMBDA=50 TZ_NARR=9 TZ_SEED=$sd TZ_NORM=1 TZ_EVENTS=1 \
      X $K 1 20 4 native online-carousel:12:$D:b$SF:hf online-greedy:12:$D:b$SF:hf:w > $C/${S}_on$sd.txt 2>&1; echo "on$sd exit=$?"; done
    grep -c "^ext_" $C/${S}_*.txt ;;
  on_*) w=$(echo $S | cut -d_ -f2); li=$(echo $S | cut -d_ -f3); lam=$(echo $LAMBDAS | cut -d' ' -f$((li + 1)))
    [ -n "$lam" ] || { echo "bad load index $li"; exit 2; }; echo "load index $li -> lambda=$lam (S=$SF)"
    set -- $(WL $w); wb=$1; rho=$2; [ $wb = 1 ] && export TZ_WBIN=1; need_pin 26 $T $D
    P=(online-greedy:$T:$D:b1:hf:w online-greedy:$T:$D:b$SF:hf:w online-carousel:$T:$D:b$SF:hf)   # 0 single, 1 static, 2 TierZK
    ORD=("0 1 2" "2 1 0" "1 2 0" "2 0 1" "0 2 1")   # pre-declared, per seed index: static before TierZK in 2 of 5 seeds, after in 3
    i=0; for sd in $SEEDS; do set -- ${ORD[$i]}; i=$((i + 1))
      TZ_G2=$G2F TZ_FREE_REF=1 TZ_LAMBDA=$lam TZ_NARR=$NARR TZ_SEED=$sd TZ_NORM=1 TZ_EVENTS=1 R s$sd $(KEY 26) 1 $rho 4 ${P[$1]} ${P[$2]} ${P[$3]}; done ;;
  pack) cd $HOME/data/work && tar czf cfinal_results_${2:-x}.tar.gz cfinal/*.txt cfinal/*.log cfinal/*.csv cfinal/*.out cfinal/*.peak cfinal/*.sh cfinal/*.env cfinal/*.md cfinal/*.json cfinal/*.py cfinal/S_FINAL cfinal/GATE_* tierzk/run_g16c4.sh runs/g16_cf_* 2>/dev/null; ls -la cfinal_results_${2:-x}.tar.gz ;;
  *) echo "unknown stage $S"; exit 2 ;;
esac
echo "stage=$S end=$(date -Is)"
