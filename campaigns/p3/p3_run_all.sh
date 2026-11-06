#!/bin/bash
# Prepare and submit campaign P3. Run from the unpacked bundle directory:  bash p3_run_all.sh
set -e
B=$(cd "$(dirname "$0")" && pwd); P=$HOME/data/work/p3; C=$HOME/data/work/cfinal; W=$HOME/data/work/tierzk
[ -z "$(compgen -e | grep '^TZ_')" ] || { echo "ERROR: unset all TZ_* variables in this shell first"; exit 1; }
[ ! -e $P ] || { echo "ERROR: $P already exists; refusing to overwrite (move it away first)"; exit 1; }
[ ! -e $HOME/data/work/runs_p3 ] || { echo "ERROR: $HOME/data/work/runs_p3 exists; move it away first"; exit 1; }
(cd $B && md5sum -c --quiet MD5SUMS) || { echo "ERROR: bundle md5 mismatch"; exit 1; }
for f in $C/params.env $C/idle_gate.sh $C/vram_sampler.sh $W/build_g16v13.sh $W/tierzk_groth16_v13 $W/tierzk_groth16_v13.cu $HOME/tierzk_nvme/bases_g1_lg26.bin $HOME/tierzk_nvme/bases_g1_lg24.bin $HOME/tierzk_nvme/bases_g2_lg24.bin; do
  [ -e $f ] || { echo "ERROR: missing $f"; exit 1; }; done
[ "$(md5sum $W/tierzk_groth16_v13.cu | cut -c1-8)" = 4694bdbd ] || { echo "ERROR: v13 source on the server is not the frozen one"; exit 1; }
[ -z "$(squeue -h -u $USER -t R,PD)" ] || { echo "ERROR: you have jobs running or pending; wait until they finish (no overlapping measurements)"; squeue -u $USER; exit 1; }
mkdir -p $P; cp $B/p3_job.sh $B/p3_run_all.sh $B/run_p3.sh $B/analysis_plan_p3.md $B/tierzk_groth16_v13p3.cu $B/v13p3.diff $B/pred_p3.py $B/pred_p3_out.txt $B/MD5SUMS $P/; chmod +x $P/*.sh
{ echo "prepared $(date -Is) on $(hostname)"; md5sum $P/analysis_plan_p3.md $P/p3_job.sh $P/run_p3.sh $P/tierzk_groth16_v13p3.cu $P/v13p3.diff $P/pred_p3.py $P/pred_p3_out.txt $W/tierzk_groth16_v13.cu $W/tierzk_groth16_v13; } > $P/p3_prepared.txt
cat $P/p3_prepared.txt
cat > $P/run_all_stages.sh <<'SH'
#!/bin/bash
P=$HOME/data/work/p3
for s in pf cb_on c26_off c26_on; do
  echo "===== $s $(date -Is)"; bash $P/p3_job.sh $s > $P/job_${s}_${SLURM_JOB_ID}.log 2>&1; tail -4 $P/job_${s}_${SLURM_JOB_ID}.log
done; echo "===== done $(date -Is)"
SH
chmod +x $P/run_all_stages.sh
J=$(sbatch --parsable -p main -A lab --gres=shard:1 --cpus-per-task=8 --mem=32G -t 36:00:00 -J tzp3 -o $P/job_p3_%j.log $P/run_all_stages.sh)
JP=$(sbatch --parsable -p main -A lab --cpus-per-task=1 --mem=2G -t 00:30:00 -J tzp3pk --dependency=afterany:$J -o $P/job_pack_%j.log --wrap "bash $P/p3_job.sh pack")
echo "submitted job $J (stages) and $JP (pack, runs after $J ends even on timeout)"; sleep 2; squeue -u $USER
echo "Result when done: $HOME/data/work/p3_results.tar.gz (md5 printed at the end of $P/job_pack_$JP.log)"
