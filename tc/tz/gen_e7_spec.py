"""Writes the E7/E8 specs and cell lists from the design of PLAN.md 2a: python3 tz/gen_e7_spec.py"""
import json, random
SEEDS = [101, 103, 107, 109, 113, 127, 131, 137, 139, 149]
RHOS = ['0.45', '0.65', '0.85']
EVEN = {0: 5, 10: 5, 14: 5, 16: 10, 19: 10, 20: 10, 21: 10, 22: 5, 24: 5}
CFGS = {f'even_k{k}': n for k, n in EVEN.items()}
CFGS.update({f'block_k{k}': 5 for k in (16, 20, 22)}); CFGS['pc_k0'] = 5
INPUTS = ['$LAB_DATA/tz/bin/tierzk_groth16_v13p4', '~/tierzk_nvme/bases_g1_lg26.bin', '~/tierzk_nvme/bases_g2_lg24.bin',
          'tz/model/tierzk_model2.py', 'tz/model/calib.json', 'tz/model/tierzk_model_rv.py', 'tz/model/recal_rm.py',
          'tz/run/cell.sh', 'tz/run/offline.sh', 'tz/run/gate.sh', 'tz/run/env.sh', 'tz/run/summarize.py']


def cells_full():
    rng = random.Random(20261206); out = []
    for i, sd in enumerate(SEEDS):   # one block per seed; the cells of a block in a fixed random order
        blk = [(cfg, rho) for cfg, n in CFGS.items() if n > i for rho in RHOS]; rng.shuffle(blk)
        out += [dict(cfg=c, rho=r, seed=sd, order='static_first' if i % 2 == 0 else 'tierzk_first') for c, r in blk]
    return out


def cells_pilot():
    return [dict(cfg='even_k19', rho='0.65', seed=101, order='static_first'), dict(cfg='block_k20', rho='0.85', seed=103, order='tierzk_first'),
            dict(cfg='pc_k0', rho='0.45', seed=107, order='static_first'), dict(cfg='even_k0', rho='0.65', seed=109, order='tierzk_first'),
            dict(cfg='even_k24', rho='0.85', seed=113, order='static_first')]


def toml(state, cells, guard, desc):
    q = lambda s: '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'
    L = ['[meta]', 'exp = "E7"', f'description = {q(desc)}', '', '[guard]'] + [f'{k} = {v}' for k, v in guard.items()]
    L += ['inputs = [' + ', '.join(q(x) for x in INPUTS) + ']', '', '[defaults]', 'reps = 1', 'warmup = 0', '']
    for cfg in sorted({c['cfg'] for c in cells}, key=lambda c: (c.split('_k')[0], int(c.split('_k')[1]))):
        L += ['[[bench]]', f'name = "off_{cfg}"', f'params = {{ state = "{state}", cfg = "{cfg}" }}',
              'run = "bash tz/run/offline.sh $LAB_DATA/tz/e7/{state} {cfg}"', 'timeout_s = 1800',
              "metrics = { b1_ms = 'b1_ms=([0-9.]+)', b2_ms = 'b2_ms=([0-9.]+)', nvme_read_mib = 'nvme_read_mib=(-?[0-9]+)', shared = 'shared=([01])' }",
              "check = 'offline_ok=1'", '']
    L += ['[[bench]]', 'name = "recal"', f'params = {{ state = "{state}" }}',
          'run = "mkdir -p results/$LAB_MACHINE/E7 && python3 -I tz/model/recal_rm.py $LAB_DATA/tz/e7/{state} tz/e7_cells_{state}.json results/$LAB_MACHINE/E7/pred_rm_recal_{state}"',
          'timeout_s = 900', "metrics = { done = 'recal_ok=(1)' }", "check = 'recal_ok=1'", '']
    for c in cells:
        L += ['[[bench]]', f'name = "on_{c["cfg"]}_r{c["rho"]}_s{c["seed"]}"',
              f'params = {{ state = "{state}", cfg = "{c["cfg"]}", rho = "{c["rho"]}", seed = "{c["seed"]}", order = "{c["order"]}" }}',
              'run = "bash tz/run/cell.sh $LAB_DATA/tz/e7/{state} {cfg} {rho} {seed} {order}"', 'timeout_s = 2700',
              "metrics = { static_mean_s = 'static_mean_s=([0-9.]+)', tierzk_mean_s = 'tierzk_mean_s=([0-9.]+)', reduction_pct = 'reduction_pct=(-?[0-9.]+)', "
              "static_p90_s = 'static_p90_s=([0-9.]+)', tierzk_p90_s = 'tierzk_p90_s=([0-9.]+)', nvme_read_mib = 'nvme_read_mib=(-?[0-9]+)', shared = 'shared=([01])' }",
              "check = 'cell_ok=1'", '']
    return '\n'.join(L)


if __name__ == '__main__':
    full, pilot = cells_full(), cells_pilot()
    json.dump(full, open('tz/e7_cells_full.json', 'w'), indent=0); json.dump(pilot, open('tz/e7_cells_pilot.json', 'w'), indent=0)
    open('specs/e7.toml', 'w').write(toml('full', full, {'pilot': 'true', 'max_hours': 64, 'approve_over_hours': 8,
        'approved': '"Vo Tan Khoa 2026-12-06: E7 and E8 design and the long whole-node job approved in the paper chat"',
        'min_free_gb': 5, 'fail_fast': 2, 'max_fail_ratio': 0.25},
        'E7 and E8 of tierzk_tc (PLAN.md 2a): offline stage of 13 configurations, recalibration, then 255 online processes in blocks by seed.'))
    open('specs/e7_pilot.toml', 'w').write(toml('pilot', pilot, {'pilot': 'true', 'max_hours': 4, 'approve_over_hours': 8, 'min_free_gb': 5},
        'Pilot of E7 and E8: one process of every configuration type (even, block, page cache, k = 0, k = 24); not used in the analysis.'))
    print(len(full), 'online cells,', len({c["cfg"] for c in full}), 'configurations; pilot', len(pilot))
