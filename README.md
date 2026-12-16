# TierZK artifact

Code and result data for *TierZK: Latency-Aware Sharing of Proving-Key Reads Among Zero-Knowledge Proofs on Memory-Constrained GPUs* (Khoa Tan Vo, Tu-Anh Nguyen-Hoang; submitted to IEEE Transactions on Computers).

TierZK streams a Groth16 proving key (BLS12-381) from storage as a cyclic tile scan. Proofs join the scan at a tile boundary and leave after one rotation with exact MSM results. Admission is bounded by host- and device-memory budgets.

## Contents

| Path | Content |
|---|---|
| `src/tierzk_groth16.cu` | The prover and measurement harness in one CUDA/C++ file. This is the final version, v13p3. |
| `campaigns/` | One folder per measurement campaign, each holding exactly the files that were run (see the table below). |
| `analysis/` | Prediction scoring, post hoc model runs and model recalibration, with their stored outputs. |
| `tools/gen_bases/` | Generators of the synthetic G1 and G2 base files that the timing runs read. |
| `tools/zkreal/` | Rust tool (arkworks). It exports keys and witnesses of the real circuits, then assembles TierZK's MSM results into Groth16 proofs and verifies them with a pairing check. |
| `circuits/` | SHA-256 and Merkle circom circuits and their inputs. |
| `results/` | Raw results of every campaign, prediction scores, and proof-verification logs. |
| `tc/` | Experiments E7 to E12 added for the IEEE TC version: kept key tiles, bursty arrivals, the polynomial phase on a second CUDA stream and a second GPU, with code, specifications, raw results and scoring scripts (see `tc/README.md`). |
| `docs/REPRODUCE.md` | Maps each result of the paper to its code and raw data, and explains how to rerun everything. |

Campaign names, which the scripts and logs use:

| Folder | Campaign | Prover | Paper |
|---|---|---|---|
| `campaigns/c4cal` | Calibration of the cost model (the logs call it C4-pre, jobs 156 and 157) | v13 | Section IV-F |
| `campaigns/cfinal` | Main campaign (C-final): job A offline, job B online. It also holds the frozen cost model `tierzk_model2.py` and its calibration `calib.json`. | v13 (`tierzk_groth16.cu` in that folder) | Sections II-C and V-B to V-D, Supplemental App. B and C |
| `campaigns/p2` | Post hoc campaign P2 (the logs call it "post") | v13p2 (key resident, S = 4/8, page cache); v13 (real circuits, 300 arrivals, 2^24 direct I/O) | Section V-B (joins inside every key component), Supplemental Table S5 |
| `campaigns/p3` | Post hoc campaign P3 | v13p3 | Section V-C (20 seeds, admission at component boundaries), Supplemental Table S6 |
| `campaigns/p4` | Post hoc campaign P4: repeated vs all-distinct base points | v13p3 (P3 binary) | Section IV-G, Supplemental App. C |

The names C1–C3 in the frozen predictions refer to earlier pilot runs, which are not part of the paper. Section, table and figure numbers in this repository refer to the manuscript submitted to IEEE Transactions on Computers. Frozen files, such as the analysis plans and stored script outputs, are kept as they were written and may name sections of an earlier draft. `tc/README.md` covers the experiments E7 to E12.

## Requirements

- **GPU and libraries:** an NVIDIA GPU with CUDA 12.x, and [sppark](https://github.com/supranational/sppark) at commit `69440fd` with blst. The code was built and tested only for `-arch=sm_120` (RTX PRO 6000 Blackwell); for another GPU, change `-arch`.
- **Memory:** 32 GiB of device memory and 16 GiB of host memory. TierZK itself needs at most 22 GiB of device memory at S = 2; the reference computation and the S = 3 sizing run need up to 31 790 MiB. The post hoc runs need up to 56 GiB of device memory and 32 GiB of host memory.
- **Storage:** about 14 GiB of NVMe space for the base files, and a further 7.5 GiB for the all-distinct files of campaign P4.
- **Software:**
  - Slurm, to run the campaign scripts as they are;
  - Python 3.10+ (standard library only);
  - for the real circuits only: Rust ≥ 1.85 and Node.js.

## Build and run

```bash
# prover (flags as used on the measurement server; BLST_ROOT = blst source tree, BLST_LIBDIR = directory of libblst.a)
nvcc -std=c++17 -O3 -arch=sm_120 -D__ADX__ -DFEATURE_BLS12_381 -DTAKE_RESPONSIBILITY_FOR_ERROR_MESSAGE -Xcompiler -pthread \
  -I$SPPARK -I$BLST_ROOT/src -I$BLST_ROOT/bindings src/tierzk_groth16.cu -x cu $SPPARK/util/all_gpus.cpp \
  -L$BLST_LIBDIR -lblst -lpthread -o tierzk_groth16

# base files
g++ -O3 -std=c++17 -I$BLST_ROOT/bindings tools/gen_bases/gen_bases.cpp   $BLST_LIBDIR/libblst.a -o gen_bases
g++ -O3 -std=c++17 -I$BLST_ROOT/bindings tools/gen_bases/gen_g2bases.cpp $BLST_LIBDIR/libblst.a -o gen_g2bases
./gen_bases 26 bases_g1_lg26.bin && ./gen_g2bases bases_g2_lg24.bin 24

# offline at n = 2^26: native, single-proof streaming, TierZK with B = 2 (5 repetitions, sparse witness)
TZ_G2=bases_g2_lg24.bin ./tierzk_groth16 bases_g1_lg26.bin 5 20 4 native stream:24:2:b1:hf stream:24:2:b2:hf

# online: 50 Poisson arrivals at 0.21 proofs/s, static batching vs TierZK, S = 2
TZ_G2=bases_g2_lg24.bin TZ_LAMBDA=0.21 TZ_NARR=50 TZ_SEED=101 TZ_NORM=1 TZ_FREE_REF=1 \
  ./tierzk_groth16 bases_g1_lg26.bin 1 20 4 online-greedy:24:2:b2:hf:w online-carousel:24:2:b2:hf
```

### Usage

`tierzk_groth16 <G1 base file> <reps> <rho %> <nnz per R1CS row> <cfg> [cfg ...]`

`rho` is the share of non-zero witness entries (not the load ρ of the paper). Run names in the logs use `rnd`, `sha` and `pos` for the three workloads.

| Workload (log name) | rho | Environment |
|---|---|---|
| sparse (`rnd`) | 20 | |
| SHA-256-like (`sha`) | 42 | `TZ_WBIN=1` (0/1 witness) |
| Poseidon-like (`pos`) | 100 | |

Configurations (`cfg`):

| cfg | Meaning |
|---|---|
| `native` | Reads each whole key component, then runs its MSM. Its results are the reference for every other configuration. |
| `stream:<lgT>:<D>:b<B>` | Tiled pipeline: tiles of 2^lgT points, D pinned buffers, B proofs per pass. B = 1 is single-proof streaming; lgT = log2 n gives whole-component double buffering (the bellperson-style baseline). |
| `online-greedy:<lgT>:<D>:b<S>:w` | Online static batching, with prefetch while idle (`w`). |
| `online-carousel:<lgT>:<D>:b<S>` | Online TierZK with S proof slots. Adding `:cb` admits proofs only at component boundaries. |

Flags: `hf` puts the H component first in the scan.

Environment variables:

| Variable | Meaning |
|---|---|
| `TZ_G2=<file>` | Adds B in G2 as the fifth key component. Used in all paper runs. |
| `TZ_LAMBDA`, `TZ_NARR`, `TZ_SEED`, `TZ_NORM=1` | Arrival rate, number of arrivals, seed, and rescaling to the nominal rate. |
| `TZ_FREE_REF=1` | Frees the memory of the reference computation before the online runs. |
| `TZ_EVENTS=1` | Logs, for each proof, its arrival, join tile and completion. |
| `TZ_TRACE=1` | Logs the read and MSM time of every tile in `stream` runs (the traces that calibrate the cost model). |
| `TZ_NODIRECT=1` | Reads through the page cache (P2/P3). |
| `TZ_KEYVRAM=1` | Keeps the key in device memory (P2). |
| `TZ_EXT=<dir>` | Real-circuit mode. Loads the `zkreal export` output and prints the MSM results for `zkreal assemble`. |
| `TZ_CORRUPT_MSM=1`, `TZ_CORRUPT_POLY=1` | Negative tests. |

Each run first computes reference results with `native`, then compares every MSM result against them. The program exits with a non-zero status (6) if any check fails.

The G1 base files hold 2^lg_n points drawn at random, with replacement, from 2^k_lg distinct points (2^14 in the paper's timing runs). The harness reads them cyclically, tile by tile, from storage, as it would read a full key (paper, Section IV-G).

## License

Apache License 2.0 (see `LICENSE`). Building the real circuits uses circom, circomlib and snarkjs (GPL-3.0). These are dependencies and are not part of this repository.
