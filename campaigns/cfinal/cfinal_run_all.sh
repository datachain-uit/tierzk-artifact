#!/bin/bash
# C-final submitter. Two Slurm jobs: A (preflight, VRAM rule, offline scale + Pareto, real circuits) then B (online grid), B after A.
# Refuses to submit unless: frozen source md5 matches, params.env filled, predictions file present (its md5 is recorded), queue empty.
set -uo pipefail
B=$(cd "$(dirname "$0")" && pwd); W=$HOME/data/work/tierzk; C=$HOME/data/work/cfinal
[ "$(md5sum < $B/tierzk_groth16.cu | cut -d' ' -f1)" = "4694bdbd814c77099b35c701695fb4e0" ] || { echo "ERROR: source md5 mismatch (v13 frozen)"; exit 1; }
cmp -s $B/tierzk_groth16.cu $W/tierzk_groth16_v13.cu || { echo "ERROR: built v13 source differs from the frozen one"; exit 1; }
grep -q "=__FILL__" $B/params.env && { echo "ERROR: params.env not filled"; exit 1; }
[ -z "$(compgen -e | grep '^TZ_')" ] || { echo "ERROR: TZ_* variables set in this shell: $(compgen -e | grep '^TZ_' | paste -sd' ' -); unset them first"; exit 1; }
grep -q "^Status: REGISTERED" $B/predictions_cfinal.md || { echo "ERROR: predictions_cfinal.md is not marked 'Status: REGISTERED'"; exit 1; }
[ -s $B/predictions_cfinal.md ] && [ -s $B/predictions_numeric.txt ] || { echo "ERROR: predictions_cfinal.md missing (must be registered before C-final)"; exit 1; }
RS=$B; [ -d $B/real_sha ] || RS=$HOME/data/work/c4pre   # real-circuit data: bundle copy, else the copy C4-pre already placed on the server
for d in real_sha real_merkle; do (cd $RS/$d && md5sum -c --quiet MD5SUMS) || { echo "ERROR: $d data md5 mismatch ($RS)"; exit 1; }; done
[ -z "$(squeue -h -u $USER -t R,PD)" ] || { echo "ERROR: another job of yours is queued/running"; squeue -u $USER; exit 1; }
[ -d $C ] && [ -n "$(ls -A $C 2>/dev/null)" ] && { echo "ERROR: $C not empty (old C-final data is never overwritten; move it first)"; exit 1; }
mkdir -p $C; cp $B/params.env $B/idle_gate.sh $B/vram_sampler.sh $B/cfinal_job.sh $B/cfinal_run_all.sh $B/predictions_cfinal.md $B/predictions_numeric.txt $B/calib.json $B/tierzk_model2.py $B/tierzk_model2_before_static_fix.py $B/make_predictions.py $C/; cp -r $RS/real_sha $RS/real_merkle $C/; chmod +x $C/*.sh
{ date -Is; md5sum $B/tierzk_groth16.cu $B/params.env $B/predictions_cfinal.md $B/predictions_numeric.txt $B/calib.json $B/tierzk_model2.py $B/make_predictions.py $B/cfinal_job.sh $B/cfinal_run_all.sh $B/idle_gate.sh $B/vram_sampler.sh $W/run_g16c4.sh $W/tierzk_groth16_v13; } > $C/prepared.txt
source $C/params.env
python3 - "$WORKLOADS" > $C/order_B.txt <<'PY'
import random, sys
st = [f"on_{w}_{i}" for w in sys.argv[1].split() for i in range(3)]   # load index -> lambda chosen after the S rule
random.Random(20261101).shuffle(st); print("\n".join(st))   # pre-declared fixed random order of the online cells
PY
echo "preflight vram real_sha real_merkle off_scale_26 off_scale_25 off_scale_24 off_pareto_24_2 off_pareto_24_3 off_pareto_25_2 off_pareto_25_3 off_pareto_23_2 off_pareto_23_3" | tr ' ' '\n' > $C/order_A.txt
cat > $C/run_part.sh <<'SH'
#!/bin/bash
C=$HOME/data/work/cfinal; P=$1
for s in $(cat $C/order_$P.txt); do echo "===== $s $(date -Is)"; bash $C/cfinal_job.sh $s > $C/job_${s}_${SLURM_JOB_ID}.log 2>&1; tail -3 $C/job_${s}_${SLURM_JOB_ID}.log; done
bash $C/cfinal_job.sh pack $P; echo "===== done $(date -Is)"
SH
chmod +x $C/run_part.sh
JA=$(sbatch --parsable -p main -A lab --gres=shard:1 --cpus-per-task=8 --mem=16G -t 20:00:00 -J tzcfA -o $C/job_A_%j.log $C/run_part.sh A)
JB=$(sbatch --parsable -p main -A lab --gres=shard:1 --cpus-per-task=8 --mem=16G -t 2-00:00:00 -J tzcfB --dependency=afterany:$JA -o $C/job_B_%j.log $C/run_part.sh B)
echo "A=$JA B=$JB"; sleep 2; squeue -u $USER; echo "Results: $HOME/data/work/cfinal_results_A.tar.gz, cfinal_results_B.tar.gz"
