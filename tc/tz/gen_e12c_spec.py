"""Writes the E12c specs and cell lists from the design of PLAN.md 2e: python3 tz/gen_e12c_spec.py
Machine hpc (HPC-UIT, one MIG 2g.35gb slice of an H200). Stages in one job: kmax probe, offline stage of loc_k0, nfs_k0 and
loc_kmax, recalibration with predictions written before the first online process, then 45 online processes (three cfgs,
rho 0.45, 0.65, 0.85, seeds 101 to 113), st2 against TierZK, in blocks by seed, policy order alternating with the seed."""
import json, random

SEEDS = [101, 103, 107, 109, 113]
RHOS = ['0.45', '0.65', '0.85']
CFGS = ['loc_k0', 'nfs_k0', 'loc_kmax']
INPUTS = ['$LAB_DATA/tz/bin/tierzk_groth16_v13p6_sm90', '$LAB_DATA/tz/keys/bases_g1_lg26.bin', '$LAB_DATA/tz/keys/bases_g2_lg24.bin',
          'tz/model/tierzk_model2.py', 'tz/model/calib.json', 'tz/model/tierzk_model_rv.py', 'tz/analysis/e9p2_static_prefetch.py',
          'tz/model/recal_e12c.py', 'tz/run/env_hpc.sh', 'tz/run/gate_hpc.sh', 'tz/run/kmax_hpc.sh', 'tz/run/offline_hpc.sh',
          'tz/run/cell_e12c.sh', 'tz/run/pfcheck.py', 'tz/run/summarize.py']


def cells_full():
    rng = random.Random(20261213); out = []
    for i, sd in enumerate(SEEDS):
        blk = [(c, r) for c in CFGS for r in RHOS]; rng.shuffle(blk)
        out += [dict(cfg=c, rho=r, seed=sd, order='static_first' if i % 2 == 0 else 'tierzk_first') for c, r in blk]
    return out


def cells_pilot():   # seed outside the analysed set; not used in the analysis
    return [dict(cfg='loc_k0', rho='0.85', seed=139, order='static_first')]


def toml(state, cells, guard, desc):
    q = lambda s: '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'
    L = ['[meta]', 'exp = "E12c"', f'description = {q(desc)}', '', '[guard]'] + [f'{k} = {v}' for k, v in guard.items()]
    L += ['inputs = [' + ', '.join(q(x) for x in INPUTS) + ']', '', '[defaults]', 'reps = 1', 'warmup = 0', '']
    ST = f'$LAB_DATA/tz/e12c/{state}'
    L += ['[[bench]]', 'name = "kmax"', f'run = "bash tz/run/kmax_hpc.sh {ST}"', 'timeout_s = 5400',
          "metrics = { kmax = 'kmax=([0-9]+)' }", "check = 'kmax_ok=1'", '']
    for c in sorted({x['cfg'] for x in cells}, key=CFGS.index):
        L += ['[[bench]]', f'name = "off_{c}"', f'run = "bash tz/run/offline_hpc.sh {ST} {c}"', 'timeout_s = 7200',
              "metrics = { b1_ms = 'b1_ms=([0-9.]+)', b2_ms = 'b2_ms=([0-9.]+)', k = 'k=([0-9]+)' }", "check = 'offline_ok=1'", '']
    L += ['[[bench]]', 'name = "recal"',
          f'run = "mkdir -p results/$LAB_MACHINE/E12c && python3 -I tz/model/recal_e12c.py {ST} tz/e12/cells_c_{state}.json results/$LAB_MACHINE/E12c/pred_e12c_{state}"',
          'timeout_s = 900', "metrics = { done = 'recal_ok=(1)' }", "check = 'recal_ok=1'", '']
    for c in cells:
        L += ['[[bench]]', f'name = "on_{c["cfg"]}_r{c["rho"]}_s{c["seed"]}"',
              f'run = "bash tz/run/cell_e12c.sh {ST} {c["cfg"]} {c["rho"]} {c["seed"]} {c["order"]}"', 'timeout_s = 14400',
              "metrics = { static_mean_s = 'static_mean_s=([0-9.]+)', tierzk_mean_s = 'tierzk_mean_s=([0-9.]+)', reduction_pct = 'reduction_pct=(-?[0-9.]+)', "
              "k = ' k=([0-9]+)', lam = 'lambda=([0-9.]+)', foreign = 'foreign=([01])' }",
              "check = 'e12c_ok=1'", '']
    return '\n'.join(L)


if __name__ == '__main__':
    full, pilot = cells_full(), cells_pilot()
    json.dump(full, open('tz/e12/cells_c_full.json', 'w'), indent=0); json.dump(pilot, open('tz/e12/cells_c_pilot.json', 'w'), indent=0)
    open('specs/e12c.toml', 'w').write(toml('full', full, {'pilot': 'true', 'max_hours': 68, 'approve_over_hours': 8,
        'approved': '"Vo Tan Khoa 2026-12-11: E12c on HPC-UIT H200 MIG 2g.35gb approved in the paper chat"',
        'min_free_gb': 5, 'fail_fast': 2, 'max_fail_ratio': 0.25},
        'E12c of tierzk_tc (PLAN.md 2e): kmax probe, offline stage of loc_k0, nfs_k0 and loc_kmax, recalibration and predictions, then 45 online processes, st2 against TierZK, on one H200 MIG 2g.35gb slice.'))
    open('specs/e12c_pilot.toml', 'w').write(toml('pilot', pilot, {'pilot': 'true', 'max_hours': 4, 'approve_over_hours': 8, 'min_free_gb': 5},
        'Pilot of E12c: kmax probe, offline stage of loc_k0, recalibration and one online process with a seed outside the analysed set; not used in the analysis.'))
    print(len(full), 'online cells; pilot', len(pilot))
