# Campaign P4: do repeated base points change the measured MSM time? (post hoc, fixed before the runs)

## Question
The timing runs read G1 base files that contain 2^14 distinct points, repeated (header k = 16384, seed 1). A real key has distinct points. Pippenger's cost is set by the scalars, but two copies of one point in the same bucket take the doubling path of the addition. This campaign measures whether the repetition changes the GPU MSM time.

## Design
- **Binary:** the unchanged P3 binary `tierzk_groth16_v13p3` (md5 ac11cb1c), with `TZ_G2` as in every paper run.
- **New files:** two all-distinct G1 files written by `gen_g1distinct.cpp` (in this bundle): P_i = S + i·Q, with S and Q drawn from seed 3, the construction `gen_g2bases.cpp` already uses for G2.
  - `bases_g1_lg24_dist.bin` (1.5 GiB) sits on the same NVMe as the repeated files.
  - `bases_g1_lg26_dist.bin` (6 GiB) sits on the HDD (`~/data`), because of the 20 GiB home quota.
  - `gen_bases.cpp` is not used here: it draws points with replacement, so even k = n gives only about 63% distinct points.
- **n = 2^24 (stage m24):** configurations `native`, `stream:23:2:b1:hf` and `stream:23:2:b2:hf` (the P2 configurations), 5 repetitions.
- **n = 2^26 (stage m26):** configurations `native` and `stream:24:2:b2:hf` (the campaign configuration of TierZK), 3 repetitions.
- **Workloads:** sparse (20%), SHA-256-like (binary, 42%) and Poseidon-like (100%), as in the main campaign.
- **Process order:** for each size and workload, four processes in the order repeated, distinct, distinct, repeated. This balances slow drift.
- **Process controls:** every process passes the idle gate, is labelled shared=1 if another GPU user appears, and checks every MSM result against the native reference computed from the same file.

## Metric and criterion
- **Primary metric:** GPU MSM time per pass (`msm_gpu_med_ms`, the median over the repetitions of a process). It excludes reads, so the HDD placement at 2^26 does not affect it.
- **Ratio:** median over the two distinct processes ÷ median over the two repeated processes, for each size, workload and configuration.
- **Secondary metric:** time per proof at 2^24, where both files are on NVMe.
- **Criterion (prediction):** |ratio − 1| ≤ 2% in every cell. The repetition then does not affect the reported times beyond run-to-run noise.
- **Reporting:** the outcome is reported whichever way it comes out. If the criterion fails, the paper states the measured difference for the affected workload and how it bears on the results.
- **Exclusions:** processes with shared=1 or a failed correctness check, listed by `analyze_p4.py`.

## Expected cost
- Generation (CPU only): a few minutes.
- Measurement: about 1 h at 2^24. At 2^26 about 1 h for the repeated file plus about 2.5 h for the distinct file, whose reads come from the HDD.
