#!/bin/bash
S=$1; C=$HOME/data/work/c4pre; W=$HOME/data/work/tierzk; cd $W
K26=$HOME/tierzk_nvme/bases_g1_lg26.bin; G2F=$HOME/tierzk_nvme/bases_g2_lg24.bin
pinned_gib() { echo $(( (6 + ($2 - 1) * (1 << ($1 - 24)) * 3 / 2) )); }   # native 6 GiB + (D-1) * 2^lgT * 96 B, in GiB (2^24 pts = 1.5 GiB)
R() { local sub=$1; shift; bash run_g16c4.sh "c4pre_${S}_${sub}" "$@"; }
echo "stage=$S start=$(date -Is)"; nvidia-smi --query-gpu=utilization.gpu,memory.used --format=csv,noheader; squeue -h -o '%i %u %T %b' | head
case $S in
  cal26a) echo "pinned ~$(pinned_gib 26 2) GiB"; TZ_G2=$G2F TZ_TRACE=1 TZ_FREE_REF=1 R a $K26 3 20 4 native stream:24:2:b3:hf stream:25:2:b3:hf stream:26:2:b3:hf ;;
  cal26b) echo "pinned ~$(pinned_gib 25 3) GiB"; TZ_G2=$G2F TZ_TRACE=1 TZ_FREE_REF=1 R b $K26 3 20 4 native stream:25:3:b3:hf stream:24:3:b3:hf ;;
  pack) cd $HOME/data/work && tar czf c4pre_results.tar.gz c4pre/*.txt c4pre/*.log runs/g16_c4pre_* 2>/dev/null; ls -la c4pre_results.tar.gz ;;
esac
echo "stage=$S end=$(date -Is)"
