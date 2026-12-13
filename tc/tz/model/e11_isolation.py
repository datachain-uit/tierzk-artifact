"""E11: module-level isolation of C4 (policy choice), offline, no GPU.

Swaps C4's calibrated discrete-event model for two SOTA modules at the same interface
(input: calibrated read and compute times of one key configuration and the expected load;
output: static batching or the shared scan), everything else fixed:
  - TightLLM (IEEE TC 2025, eqs. 2-5): analytic per-batch time max(compute, transfer) from
    offline-profiled compute and bandwidth, objective throughput. Ported as
    G(policy) = S / max(S * (MSM + POLY), reads per pass), with the same calibration.
  - Johnson et al. (VLDB 2007): share when I/O is the bottleneck, read here as R/M >= 1.
    The threshold is this paper's reading, not a number of theirs.

  python3 e11_isolation.py register <pred_rm_out.json> <calib.json> <out.txt>
      Registered predictions from the frozen model only (no E7/E8 data is read).
  python3 e11_isolation.py score <pred_e11_registered.txt> <E7 results dir> <out.txt>
      Scores the registered choices on the measured cells by the rules in PLAN.md 2d.
"""
import hashlib
import json
import sys

S = 2


def md5(p):
    return hashlib.md5(open(p, 'rb').read()).hexdigest()


def median(xs):
    xs = sorted(xs)
    n = len(xs)
    return xs[n // 2] if n % 2 else 0.5 * (xs[n // 2 - 1] + xs[n // 2])


def cells(d):
    out = []
    for arm, src in (('even', d['E7']), ('block', d['E8_block'])):
        for k, loads in src.items():
            lv = d['by_level'][f'{arm}_{k}']
            for L in loads:
                st = median([r['static_s'] for r in L['rows']])
                tz = median([r['tierzk_s'] for r in L['rows']])
                out.append(dict(cell=f'{arm}_{k}_{L["rho"]}', arm=arm, k=int(k), rho=L['rho'], rm=lv['rm'],
                                read=lv['read_ms'], msm=lv['msm_ms'], st=st, tz=tz))
    return out


def register(pred, calib, outp):
    d = json.load(open(pred))
    c = json.load(open(calib))
    poly = c['poly_ms']
    L = [f'# E11 REGISTERED PREDICTIONS (tierzk_tc), module-level isolation of C4. Frozen-model outputs only.',
         f'# inputs: {pred.split("/")[-1]} {md5(pred)[:8]}, {calib.split("/")[-1]} {md5(calib)[:8]}, '
         f'e11_isolation.py {md5(__file__)[:8]}; S = {S}; poly_ms = {poly:.1f}',
         '# cell | R/M | TightLLM port G_static, G_TierZK (proofs/s) | tie | choices: DES model, R/M>=1 rule, '
         'TightLLM port (tie -> static) | model-predicted regret % of each rule']
    wrong = {'rm1': 0, 'tight': 0, 'always_tz': 0}
    reg = {'model': [], 'rm1': [], 'tight': [], 'always_tz': []}
    ties = 0
    rows = cells(d)
    for r in rows:
        t_pass = max(S * (r['msm'] + poly), r['read'])
        g_st = g_tz = S / t_pass * 1000.0          # same bytes read per pass, same MSM and POLY work per proof
        tie = abs(g_st - g_tz) <= 0.01 * g_st
        ties += tie
        ch = d['choice'][r['cell']]
        model = ch['model']
        rm1 = ch['rm1']
        tight = 'static' if tie else ('static' if g_st > g_tz else 'tierzk')
        best = min(r['st'], r['tz'])
        lat = {'static': r['st'], 'tierzk': r['tz']}

        def rg(p):
            return 100.0 * (lat[p] - best) / best
        for name, p in (('model', model), ('rm1', rm1), ('tight', tight), ('always_tz', 'tierzk')):
            reg[name].append(rg(p))
            if name != 'model' and p != model:
                wrong[name] += 1
        L.append(f'{r["cell"]:16s} R/M {r["rm"]:.3f} | G {g_st:.4f} {g_tz:.4f} | tie {tie} | '
                 f'{model:6s} {rm1:6s} {tight:6s} | {rg(model):5.2f} {rg(rm1):5.2f} {rg(tight):5.2f}')
    n = len(rows)
    L.append('## Summary')
    L.append(f'cells {n}; TightLLM port ties in {ties} of {n} cells (|G_static - G_TierZK| <= 1%)')
    L.append(f'disagreements with the DES model: R/M>=1 rule {wrong["rm1"]}, TightLLM port {wrong["tight"]}, '
             f'always TierZK {wrong["always_tz"]}')
    for name in ('model', 'rm1', 'tight', 'always_tz'):
        v = reg[name]
        L.append(f'model-predicted regret of {name:9s}: mean {sum(v) / n:.2f}%, max {max(v):.2f}%, '
                 f'cells with regret > 0: {sum(x > 0 for x in v)}')
    open(outp, 'w').write('\n'.join(L) + '\n')
    print('\n'.join(L[-6:]))


def score(reg_txt, results_dir, outp):
    """Score the registered choices on the measured E7/E8 cells (PLAN.md 2d). Processes with status other than ok or
    with metric_shared != 0 are kept out of the primary analysis, as in E7."""
    import csv
    import glob
    import re
    choices = {}
    for ln in open(reg_txt):
        m = re.match(r'^(even|block)_(\d+)_([0-9.]+)\s+R/M\s+([0-9.]+)\s+\|.*\|\s*tie \w+ \|\s*(\w+)\s+(\w+)\s+(\w+)\s+\|', ln)
        if m:
            choices[(m[1], int(m[2]), float(m[3]))] = dict(model=m[5], rm1=m[6], tight=m[7], always_tz='tierzk',
                                                           always_st='static')
    meas = {}
    for f in sorted(glob.glob(f'{results_dir}/*_on_*.csv')):
        for r in csv.DictReader(open(f)):
            m = re.match(r'^on_(even|block)_k(\d+)_r([0-9.]+)_s(\d+)$', r['bench'])
            if not m or r['status'] != 'ok' or r.get('metric_shared', '0') not in ('0', '0.0'):
                continue
            key = (m[1], int(m[2]), float(m[3]))
            meas.setdefault(key, []).append((float(r['metric_static_mean_s']), float(r['metric_tierzk_mean_s'])))
    L = [f'# E11 SCORE: registered choices ({reg_txt.split("/")[-1]} {md5(reg_txt)[:8]}) on measured cells of '
         f'{results_dir}', '# cell | seeds | median static, TierZK (s) | better | regret % of model, rm1, tight, '
         'always_tz, always_st']
    rules = ['model', 'rm1', 'tight', 'always_tz', 'always_st']
    wrong = dict.fromkeys(rules, 0)
    reg = {r: [] for r in rules}
    missing = []
    for key in sorted(choices):
        if key not in meas:
            missing.append(key)
            continue
        st = median([a for a, _ in meas[key]])
        tz = median([b for _, b in meas[key]])
        lat = {'static': st, 'tierzk': tz}
        best = min(st, tz)
        better = 'tierzk' if tz < st else 'static'
        row = []
        for r in rules:
            g = 100.0 * (lat[choices[key][r]] - best) / best
            reg[r].append(g)
            wrong[r] += choices[key][r] != better
            row.append(f'{g:5.2f}')
        L.append(f'{key[0]}_{key[1]}_{key[2]:<5} | {len(meas[key]):2d} | {st:.3f} {tz:.3f} | {better:6s} | ' + ' '.join(row))
    n = len(reg['model'])
    L.append('## Summary')
    L.append(f'cells scored {n} of {len(choices)}; missing {len(missing)}')
    for r in rules:
        if n:
            L.append(f'{r:9s}: wrong {wrong[r]:2d} of {n}; regret mean {sum(reg[r]) / n:.2f}%, max {max(reg[r]):.2f}%')
    open(outp, 'w').write('\n'.join(L) + '\n')
    print('\n'.join(L[-7:]))


if __name__ == '__main__':
    if sys.argv[1] == 'register':
        register(*sys.argv[2:5])
    elif sys.argv[1] == 'score':
        score(*sys.argv[2:5])
