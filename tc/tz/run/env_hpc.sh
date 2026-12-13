#!/bin/bash
# Shared settings of the E12c runs on HPC-UIT (one MIG 2g.35gb slice of an H200). cfg names: loc_k0 and loc_kmax (key read
# from the node's own NVMe copy in $TZ_LOCAL, nothing or kmax tiles evenly spaced in device memory), nfs_k0 (key read from
# the shared network storage /datastore, nothing resident). kmax is found by tz/run/kmax_hpc.sh in the job and kept in <state>/kmax.
BIN="${LAB_DATA:?LAB_DATA unset}/tz/bin"; P6="$BIN/tierzk_groth16_v13p6_sm90"
KNFS="$LAB_DATA/tz/keys"; KLOC="${TZ_LOCAL:?TZ_LOCAL unset}"
DEV=$(basename "$(df --output=source "$KLOC" | tail -1)")
cfg_k() {   # cfg_k <state dir> <cfg>: number of resident tiles
  case "$2" in loc_k0|nfs_k0) echo 0 ;; loc_kmax) cat "$1/kmax" ;; *) echo "unknown cfg $2" >&2; return 1 ;; esac; }
cfg_env() { local k; k=$(cfg_k "$1" "$2") || return 1; echo "TZ_KEYVRAM_TILES=$k"; }
cfg_keys() {   # prints the G1 and G2 key paths of a cfg
  case "$1" in nfs_*) echo "$KNFS/bases_g1_lg26.bin $KNFS/bases_g2_lg24.bin" ;; *) echo "$KLOC/bases_g1_lg26.bin $KLOC/bases_g2_lg24.bin" ;; esac; }
nvme_read_mib() { awk -v d="$DEV" '$3==d {print int($6*512/1048576)}' /proc/diskstats | head -1; }
