# Synthetic base files

The timing runs read the key from these files (paper, Section IV-G). There is one G1 file per instance size and one G2 file of 2^24 points. The harness reads them cyclically, tile by tile, with direct I/O.

| Program | Usage | Writes |
|---|---|---|
| `gen_bases.cpp` (G1) | `gen_bases <lg_n> <out.bin> [k_lg=14] [seed=1]` | 4096-byte TZKBASE2 header, then 2^lg_n BLS12-381 G1 affine points (96 B each), each drawn at random (with replacement) from 2^k_lg distinct points |
| `gen_g1distinct.cpp` (G1, campaign P4) | `gen_g1distinct <out.bin> <log2 n> [seed=3]` | 4096-byte TZKBASE2 header, then 2^n distinct G1 points P_i = S + i·Q (96 B each) |
| `gen_g2bases.cpp` (G2) | `gen_g2bases <out.bin> <log2 n> [seed]` | 4096-byte TZKBASE2 header, then 2^n distinct G2 points P_i = S + i·Q (192 B each) |

Build each program against blst: `g++ -O3 -std=c++17 -I$BLST_ROOT/bindings gen_bases.cpp $BLST_LIBDIR/libblst.a -o gen_bases`.

Files used in the paper:
- `bases_g1_lg24.bin`, `bases_g1_lg25.bin`, `bases_g1_lg26.bin`: `gen_bases 24|25|26 <file>` (defaults k_lg = 14 and seed = 1, as recorded in the headers of the server files).
- `bases_g1_lg22_k22.bin`: drawn from 2^22 distinct points, for the preflight checks: `gen_bases 22 bases_g1_lg22_k22.bin 22 2` (header: k = 2^22, seed = 2). Because of drawing with replacement, about 63% of its points are distinct.
- `bases_g1_lg24_dist.bin`, `bases_g1_lg26_dist.bin` (campaign P4, all points distinct): `gen_g1distinct <file> 24|26 3`, run by `campaigns/p4/p4_job.sh gen`.
- `bases_g2_lg24.bin`: 16 777 216 G2 points, 3 221 229 568 bytes including the header. The generation log is in `results/c4pre_results.tar.gz` (`c4pre/job_g2gen_156.log`).
