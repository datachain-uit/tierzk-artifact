#!/bin/bash
# Prepare and submit the post-hoc campaign P2. Run from the unpacked bundle directory:  bash post_run_all.sh
set -e
B=$(cd "$(dirname "$0")" && pwd); P=$HOME/data/work/post; C=$HOME/data/work/cfinal; W=$HOME/data/work/tierzk
[ -z "$(compgen -e | grep '^TZ_')" ] || { echo "ERROR: unset all TZ_* variables in this shell first"; exit 1; }
[ ! -e $P ] || { echo "ERROR: $P already exists; refusing to overwrite (move it away first)"; exit 1; }
[ ! -e $HOME/data/work/runs_post ] || { echo "ERROR: $HOME/data/work/runs_post exists; move it away first"; exit 1; }
(cd $B && md5sum -c --quiet MD5SUMS) || { echo "ERROR: bundle md5 mismatch"; exit 1; }
for f in $C/params.env $C/idle_gate.sh $C/vram_sampler.sh $C/real_sha/keyA.bin $C/real_sha/keyB1.bin $C/real_sha/keyL.bin $C/real_sha/keyH.bin $C/real_sha/keyB2.bin $C/real_merkle/keyA.bin $C/real_merkle/keyB1.bin $C/real_merkle/keyL.bin $C/real_merkle/keyH.bin $C/real_merkle/keyB2.bin $W/build_g16v13.sh $W/tierzk_groth16_v13 $W/tierzk_groth16_v13.cu; do
  [ -e $f ] || { echo "ERROR: missing $f"; exit 1; }; done
[ "$(md5sum $W/tierzk_groth16_v13.cu | cut -c1-8)" = 4694bdbd ] || { echo "ERROR: v13 source on the server is not the frozen one"; exit 1; }
[ -z "$(squeue -h -u $USER -t R,PD)" ] || { echo "ERROR: you have jobs running or pending; wait until they finish (no overlapping measurements)"; squeue -u $USER; exit 1; }
mkdir -p $P; cp $B/post_job.sh $B/run_post.sh $B/analysis_plan.md $B/tierzk_groth16_v13p2.cu $B/v13p2.diff $B/MD5SUMS $B/pred_sb.py $B/pred_sb_out.txt $P/; chmod +x $P/*.sh
{ echo "prepared $(date -Is) on $(hostname)"; md5sum $P/analysis_plan.md $P/post_job.sh $P/run_post.sh $P/tierzk_groth16_v13p2.cu $P/v13p2.diff $W/tierzk_groth16_v13.cu $W/tierzk_groth16_v13; } > $P/post_prepared.txt
cat $P/post_prepared.txt
cat > $P/run_all_stages.sh <<'SH'
#!/bin/bash
P=$HOME/data/work/post
for s in pf kv_off kv_on sb_off sb_on rj fs_off_direct fs_off_cache fs_on_direct fs_on_cache lr; do
  echo "===== $s $(date -Is)"; bash $P/post_job.sh $s > $P/job_${s}_${SLURM_JOB_ID}.log 2>&1; tail -4 $P/job_${s}_${SLURM_JOB_ID}.log
done; echo "===== done $(date -Is)"
SH
chmod +x $P/run_all_stages.sh
J=$(sbatch --parsable -p main -A lab --gres=shard:1 --cpus-per-task=8 --mem=32G -t 36:00:00 -J tzpost -o $P/job_post_%j.log $P/run_all_stages.sh)
JP=$(sbatch --parsable -p main -A lab --cpus-per-task=1 --mem=2G -t 00:30:00 -J tzpostpk --dependency=afterany:$J -o $P/job_pack_%j.log --wrap "bash $P/post_job.sh pack")
echo "submitted job $J (stages) and $JP (pack, runs after $J ends even on timeout)"; sleep 2; squeue -u $USER
echo "Result when done: $HOME/data/work/post_results.tar.gz (md5 printed at the end of $P/job_pack_$JP.log)"
