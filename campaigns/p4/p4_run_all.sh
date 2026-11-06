#!/bin/bash
# Prepare and submit campaign P4. Run from the unpacked bundle directory:  bash p4_run_all.sh
set -e
B=$(cd "$(dirname "$0")" && pwd); P=$HOME/data/work/p4; C=$HOME/data/work/cfinal; W=$HOME/data/work/tierzk
[ -z "$(compgen -e | grep '^TZ_')" ] || { echo "ERROR: unset all TZ_* variables in this shell first"; exit 1; }
[ ! -e $P ] || { echo "ERROR: $P already exists; move it away first"; exit 1; }
[ ! -e $HOME/data/work/runs_p4 ] || { echo "ERROR: $HOME/data/work/runs_p4 exists; move it away first"; exit 1; }
(cd $B && md5sum -c --quiet MD5SUMS) || { echo "ERROR: bundle md5 mismatch"; exit 1; }
for f in $C/params.env $C/idle_gate.sh $C/vram_sampler.sh $W/tierzk_groth16_v13p3 $HOME/tierzk_nvme/bases_g1_lg24.bin $HOME/tierzk_nvme/bases_g1_lg26.bin $HOME/tierzk_nvme/bases_g2_lg24.bin; do
  [ -e $f ] || { echo "ERROR: missing $f"; exit 1; }; done
u=$(du -sk $HOME 2>/dev/null | cut -f1); [ "$u" -lt $((17 * 1024 * 1024)) ] || { echo "ERROR: home uses $((u / 1024 / 1024)) GiB; the 1.5 GiB file would exceed the 20 GiB quota"; exit 1; }
[ "$(md5sum $W/tierzk_groth16_v13p3 | cut -c1-8)" = ac11cb1c ] || { echo "ERROR: v13p3 binary is not the one used in P3"; exit 1; }
[ -z "$(squeue -h -u $USER -t R,PD)" ] || { echo "ERROR: you have jobs running or pending; wait until they finish"; squeue -u $USER; exit 1; }
mkdir -p $P; cp $B/p4_job.sh $B/p4_run_all.sh $B/run_p4.sh $B/analysis_plan_p4.md $B/analyze_p4.py $B/gen_g1distinct.cpp $B/MD5SUMS $P/; chmod +x $P/*.sh
{ echo "prepared $(date -Is) on $(hostname)"; md5sum $P/analysis_plan_p4.md $P/analyze_p4.py $P/p4_job.sh $P/run_p4.sh $P/gen_g1distinct.cpp $W/tierzk_groth16_v13p3; } > $P/p4_prepared.txt; cat $P/p4_prepared.txt
cat > $P/run_all_stages.sh <<'SH'
#!/bin/bash
P=$HOME/data/work/p4
for s in pf m24 m26; do echo "===== $s $(date -Is)"; bash $P/p4_job.sh $s > $P/job_${s}_${SLURM_JOB_ID}.log 2>&1; tail -4 $P/job_${s}_${SLURM_JOB_ID}.log; done
echo "===== done $(date -Is)"
SH
chmod +x $P/run_all_stages.sh
JG=$(sbatch --parsable -p main -A lab --cpus-per-task=2 --mem=4G -t 01:00:00 -J tzp4gen -o $P/job_gen_%j.log --wrap "bash $P/p4_job.sh gen")
J=$(sbatch --parsable -p main -A lab --gres=shard:1 --cpus-per-task=8 --mem=32G -t 12:00:00 -J tzp4 --dependency=afterany:$JG -o $P/job_p4_%j.log $P/run_all_stages.sh)
JP=$(sbatch --parsable -p main -A lab --cpus-per-task=1 --mem=2G -t 00:30:00 -J tzp4pk --dependency=afterany:$J -o $P/job_pack_%j.log --wrap "bash $P/p4_job.sh pack")
echo "submitted $JG (generate files, CPU only), $J (measure; starts after $JG ends and stops at the preflight if generation failed), $JP (pack)"; sleep 2; squeue -u $USER
echo "Result when done: $HOME/data/work/p4_results.tar.gz (md5 at the end of $P/job_pack_$JP.log)"
