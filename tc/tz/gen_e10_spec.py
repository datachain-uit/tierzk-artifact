"""Writes the E10 specs and cell lists from the design of PLAN.md 2c: python3 tz/gen_e10_spec.py
Cells: the E7 anchors even_k0 (R/M 2.39) and even_k24 (R/M 0) at the E7 loads and the first five E7 seeds, with H2 arrivals
of CV2 = 4. The loads are read from the E7 job's recalibration (results/uitgpu/E7/pred_rm_recal_full.json)."""
import hashlib, json, random

REC = 'results/uitgpu/E7/pred_rm_recal_full.json'
SEEDS = [101, 103, 107, 109, 113]
RHOS = ['0.45', '0.65', '0.85']
CFGS = ['even_k0', 'even_k24']
CV2 = '4'
LAM = {(c['cfg'], c['rho']): f"{c['lam']:.2f}" for c in json.load(open(REC))['cells']}
sha = lambda p: hashlib.sha256(open(p, 'rb').read()).hexdigest()
PINNED = [REC, 'tz/e10/pred_burst_registered.txt', 'tz/e10/pred_burst_registered.json']
INPUTS = ['$LAB_DATA/tz/bin/tierzk_groth16_v13p5', '$LAB_DATA/tz/e7/full/lambdas.tsv', '~/tierzk_nvme/bases_g1_lg26.bin',
          '~/tierzk_nvme/bases_g2_lg24.bin', 'tz/model/tierzk_model2.py', 'tz/model/calib.json', 'tz/model/tierzk_model_rv.py',
          'tz/model/burst.py', 'tz/model/pred_burst.py', 'tz/run/cell_burst.sh', 'tz/run/arrcheck.py', 'tz/run/gate.sh',
          'tz/run/env.sh', 'tz/run/summarize.py'] + PINNED


def cells_full():
    rng = random.Random(20261207); out = []
    for i, sd in enumerate(SEEDS):   # one block per seed; the cells of a block in a fixed random order
        blk = [(cfg, rho) for cfg in CFGS for rho in RHOS]; rng.shuffle(blk)
        out += [dict(cfg=c, rho=r, seed=sd, order='static_first' if i % 2 == 0 else 'tierzk_first', lam=LAM[(c, r)]) for c, r in blk]
    return out


def cells_pilot():   # seeds outside the analysed set; not used in the analysis
    return [dict(cfg='even_k0', rho='0.85', seed=139, order='static_first', lam=LAM[('even_k0', '0.85')]),
            dict(cfg='even_k24', rho='0.45', seed=149, order='tierzk_first', lam=LAM[('even_k24', '0.45')])]


def toml(state, cells, guard, desc):
    q = lambda s: '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'
    L = ['[meta]', 'exp = "E10"', f'description = {q(desc)}', '', '[guard]'] + [f'{k} = {v}' for k, v in guard.items()]
    L += ['inputs = [' + ', '.join(q(x) for x in INPUTS) + ']',
          'inputs_sha256 = { ' + ', '.join(f'{q(p)} = {q(sha(p))}' for p in PINNED) + ' }', '', '[defaults]', 'reps = 1', 'warmup = 0', '']
    L += ['[[bench]]', 'name = "pred"', f'params = {{ state = "{state}" }}',
          f'run = "mkdir -p results/$LAB_MACHINE/E10 && python3 -I tz/model/pred_burst.py {REC} results/$LAB_MACHINE/E10/pred_burst_job_{{state}} '
          f'&& cmp tz/e10/pred_burst_registered.txt results/$LAB_MACHINE/E10/pred_burst_job_{{state}}.txt && echo pred_same=1"',
          'timeout_s = 900', "metrics = { same = 'pred_same=(1)' }", "check = 'pred_same=1'", '']
    for c in cells:
        L += ['[[bench]]', f'name = "on_{c["cfg"]}_r{c["rho"]}_s{c["seed"]}_cv{CV2}"',
              f'params = {{ state = "{state}", cfg = "{c["cfg"]}", rho = "{c["rho"]}", seed = "{c["seed"]}", order = "{c["order"]}", cv2 = "{CV2}", lam = "{c["lam"]}" }}',
              'run = "bash tz/run/cell_burst.sh $LAB_DATA/tz/e10/{state} {cfg} {rho} {seed} {order} {cv2} {lam}"', 'timeout_s = 2700',
              "metrics = { static_mean_s = 'static_mean_s=([0-9.]+)', tierzk_mean_s = 'tierzk_mean_s=([0-9.]+)', reduction_pct = 'reduction_pct=(-?[0-9.]+)', "
              "static_p90_s = 'static_p90_s=([0-9.]+)', tierzk_p90_s = 'tierzk_p90_s=([0-9.]+)', nvme_read_mib = 'nvme_read_mib=(-?[0-9]+)', "
              "shared = 'shared=([01])', arr_diff_ms = 'max_abs_diff_ms=([0-9.]+)' }",
              "check = 'burst_ok=1'", '']
    return '\n'.join(L)


if __name__ == '__main__':
    full, pilot = cells_full(), cells_pilot()
    json.dump(full, open('tz/e10/cells_full.json', 'w'), indent=0); json.dump(pilot, open('tz/e10/cells_pilot.json', 'w'), indent=0)
    open('specs/e10.toml', 'w').write(toml('full', full, {'pilot': 'true', 'max_hours': 10, 'approve_over_hours': 8,
        'approved': '"Vo Tan Khoa 2026-12-06: E10 (bursty arrivals, about 4 hours on the whole node after E7) approved in the paper chat"',
        'min_free_gb': 5, 'fail_fast': 2, 'max_fail_ratio': 0.25},
        'E10 of tierzk_tc (PLAN.md 2c): registered predictions recomputed and compared, then 30 online processes with H2 arrivals (CV2 = 4) at the E7 anchors k = 0 and 24, in blocks by seed.'))
    open('specs/e10_pilot.toml', 'w').write(toml('pilot', pilot, {'pilot': 'true', 'max_hours': 2, 'approve_over_hours': 8, 'min_free_gb': 5},
        'Pilot of E10: the prediction check and one process at each anchor with seeds outside the analysed set; not used in the analysis.'))
    print(len(full), 'online cells; pilot', len(pilot))
