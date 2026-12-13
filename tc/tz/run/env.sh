#!/bin/bash
# Shared settings of the E7/E8 runs. cfg names: even_k<k> (k resident tiles evenly spaced), block_k<k> (first k ring
# positions), pc_k0 (reads through the page cache, nothing resident).
BIN="${LAB_DATA:?LAB_DATA unset}/tz/bin"; P4="$BIN/tierzk_groth16_v13p4"
KD="$HOME/tierzk_nvme"; K26="$KD/bases_g1_lg26.bin"; G2="$KD/bases_g2_lg24.bin"
DEV=$(basename "$(df --output=source "$KD" | tail -1)")
cfg_env() {   # prints the environment of one configuration
  case "$1" in
    even_k*) echo "TZ_KEYVRAM_TILES=${1#even_k}" ;;
    block_k*) echo "TZ_KEYVRAM_TILES=block:${1#block_k}" ;;
    pc_k0) echo "TZ_NODIRECT=1" ;;
    *) echo "unknown cfg $1" >&2; return 1 ;;
  esac
}
warm_cache() { cat "$K26" "$G2" > /dev/null; }   # page cache: re-read the 9 GiB of base files before every process
nvme_read_mib() { awk -v d="$DEV" '$3==d {print int($6*512/1048576)}' /proc/diskstats; }
