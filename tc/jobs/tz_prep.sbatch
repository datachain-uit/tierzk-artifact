#!/usr/bin/env bash
#SBATCH --job-name=tz-prep
#SBATCH --qos=normal
#SBATCH --gres=shard:1
#SBATCH --cpus-per-task=8
#SBATCH --mem=24G
#SBATCH --time=08:00:00
#SBATCH --output=results/slurm-%x-%j.out
# E7/E8 preparation, untimed (QOS normal, second slot): quota, toolchain, builds, base files on the home NVMe, smoke tests.
source jobs/common.sh
require_clean
bash tz/prep.sh
