"""Writes the E12a specs and cell lists from the design of PLAN.md 2e: python3 tz/gen_e12a_spec.py
Cells: even k = 0, 16, 19, 20, 21, 22, 24 and block k = 16, 20, 22 at the three E7 loads and the five seeds 101 to 113 (150
processes), each running st2 (static batching with the streamed prefetch of v13p6) and TierZK on the same arrivals. The loads
are those of the E7 job (results/uitgpu/E7/lambdas.tsv); the cell script checks them against the job's own copy."""
import hashlib, json, random

E7 = 'results/uitgpu/E7'
SEEDS = [101, 103, 107, 109, 113]
RHOS = ['0.45', '0.65', '0.85']
CFGS = ['even_k0', 'even_k16', 'even_k19', 'even_k20', 'even_k21', 'even_k22', 'even_k24', 'block_k16', 'block_k20', 'block_k22']
LAM = {(c, r): l for c, r, l in (x.split() for x in open(f'{E7}/lambdas.tsv'))}
sha = lambda p: hashlib.sha256(open(p, 'rb').read()).hexdigest()
PINNED = [f'{E7}/pred_rm_recal_full.json', f'{E7}/lambdas.tsv', 'tz/e12/pred_e12a_registered.txt', 'tz/e12/pred_e12a_registered.json']
INPUTS = ['$LAB_DATA/tz/bin/tierzk_groth16_v13p6', '$LAB_DATA/tz/e7/full/lambdas.tsv', '~/tierzk_nvme/bases_g1_lg26.bin',
          '~/tierzk_nvme/bases_g2_lg24.bin', 'tz/model/tierzk_model2.py', 'tz/model/calib.json', 'tz/model/tierzk_model_rv.py',
          'tz/analysis/e9p2_static_prefetch.py', 'tz/model/pred_e12a.py', 'tz/run/cell_e12a.sh', 'tz/run/pfcheck.py',
          'tz/run/gate.sh', 'tz/run/env.sh', 'tz/run/summarize.py'] + PINNED
# The registered text's first line carries its writing time; the body (every prediction) must be reproduced exactly.
PRED = ('mkdir -p results/$LAB_MACHINE/E12a && python3 -I tz/model/pred_e12a.py results/$LAB_MACHINE/E12a/pred_e12a_job_{state} '
        '&& cmp <(tail -n +2 tz/e12/pred_e12a_registered.txt) <(tail -n +2 results/$LAB_MACHINE/E12a/pred_e12a_job_{state}.txt) && echo pred_same=1')


def cells_full():
    rng = random.Random(20261211); out = []
    for i, sd in enumerate(SEEDS):   # one block per seed; the cells of a block in a fixed random order; policy order alternates by seed
        blk = [(cfg, rho) for cfg in CFGS for rho in RHOS]; rng.shuffle(blk)
        out += [dict(cfg=c, rho=r, seed=sd, order='static_first' if i % 2 == 0 else 'tierzk_first', lam=LAM[(c, r)]) for c, r in blk]
    return out


def cells_pilot():   # seeds outside the analysed set, not used in the analysis; even k = 20 is the case whose two prefetched tiles
    return [dict(cfg='even_k20', rho='0.45', seed=139, order='static_first', lam=LAM[('even_k20', '0.45')]),   # share a buffer in v13p5
            dict(cfg='block_k20', rho='0.85', seed=149, order='tierzk_first', lam=LAM[('block_k20', '0.85')])]


def toml(state, cells, guard, desc):
    q = lambda s: '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'
    L = ['[meta]', 'exp = "E12a"', f'description = {q(desc)}', '', '[guard]'] + [f'{k} = {v}' for k, v in guard.items()]
    L += ['inputs = [' + ', '.join(q(x) for x in INPUTS) + ']',
          'inputs_sha256 = { ' + ', '.join(f'{q(p)} = {q(sha(p))}' for p in PINNED) + ' }', '', '[defaults]', 'reps = 1', 'warmup = 0', '']
    L += ['[[bench]]', 'name = "pred"', f'params = {{ state = "{state}" }}', f'run = {q(PRED)}',
          'timeout_s = 900', "metrics = { same = 'pred_same=(1)' }", "check = 'pred_same=1'", '']
    for c in cells:
        L += ['[[bench]]', f'name = "on_{c["cfg"]}_r{c["rho"]}_s{c["seed"]}_st2"',
              f'params = {{ state = "{state}", cfg = "{c["cfg"]}", rho = "{c["rho"]}", seed = "{c["seed"]}", order = "{c["order"]}", lam = "{c["lam"]}" }}',
              'run = "bash tz/run/cell_e12a.sh $LAB_DATA/tz/e12a/{state} {cfg} {rho} {seed} {order} {lam}"', 'timeout_s = 2700',
              "metrics = { static_mean_s = 'static_mean_s=([0-9.]+)', tierzk_mean_s = 'tierzk_mean_s=([0-9.]+)', reduction_pct = 'reduction_pct=(-?[0-9.]+)', "
              "static_p90_s = 'static_p90_s=([0-9.]+)', tierzk_p90_s = 'tierzk_p90_s=([0-9.]+)', nvme_read_mib = 'nvme_read_mib=(-?[0-9]+)', "
              "shared = 'shared=([01])' }",
              "check = 'e12a_ok=1'", '']
    return '\n'.join(L)


if __name__ == '__main__':
    full, pilot = cells_full(), cells_pilot()
    json.dump(full, open('tz/e12/cells_full.json', 'w'), indent=0); json.dump(pilot, open('tz/e12/cells_pilot.json', 'w'), indent=0)
    open('specs/e12a.toml', 'w').write(toml('full', full, {'pilot': 'true', 'max_hours': 30, 'approve_over_hours': 8,
        'approved': '"Vo Tan Khoa 2026-12-11: E12a (fair static baseline st2, about 17 hours on the whole node) approved in the paper chat"',
        'min_free_gb': 5, 'fail_fast': 2, 'max_fail_ratio': 0.25},
        'E12a of tierzk_tc (PLAN.md 2e): registered predictions recomputed and compared, then 150 online processes, st2 against TierZK, at even k = 0, 16, 19, 20, 21, 22, 24 and block k = 16, 20, 22, three E7 loads, five seeds, in blocks by seed.'))
    open('specs/e12a_pilot.toml', 'w').write(toml('pilot', pilot, {'pilot': 'true', 'max_hours': 2, 'approve_over_hours': 8, 'min_free_gb': 5},
        'Pilot of E12a: the prediction check and two processes (even k = 20, block k = 20) with seeds outside the analysed set; not used in the analysis.'))
    print(len(full), 'online cells; pilot', len(pilot))
