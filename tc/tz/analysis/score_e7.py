"""Score E7 and E8 against the registered predictions P-RM1 to P-RM6 (PLAN.md section 2b), by the analysis rules there.

    python3 -I tz/analysis/score_e7.py <E7 results dir> <pred_rm_out.json (registered)> <out prefix>
Primary analysis: processes with status ok, shared = 0 and msm_mismatch = 0 in both policies.
"""
import csv
import glob
import hashlib
import json
import math
import os
import random
import re
import statistics as st
import sys

from scipy.stats import wilcoxon

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'model'))
import tierzk_model_rv as R  # noqa: E402  decompose(), ols_slope(): the same definitions as the registered model run

RD, PRED, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
EVEN = [0, 10, 14, 16, 19, 20, 21, 22, 24]
BLOCK = [16, 20, 22]
RHOS = ['0.45', '0.65', '0.85']
L = []


def P(s=''):
    L.append(s)


def md5(p):
    return hashlib.md5(open(p, 'rb').read()).hexdigest()


recal = json.load(open(os.path.join(RD, 'pred_rm_recal_full.json')))
CFG = recal['cfg']
pred = json.load(open(PRED))

# ---------------------------------------------------------------- read processes
runs = []
for f in sorted(glob.glob(os.path.join(RD, '*_on_*.csv'))):
    for r in csv.DictReader(open(f)):
        m = re.match(r'^on_(even|block|pc)_k(\d+)_r([0-9.]+)_s(\d+)$', r['bench'])
        if not m:
            continue
        log = os.path.join(RD, 'logs', f'{r["run_id"]}_r0.out') if False else None
        lg = glob.glob(os.path.join(RD, 'logs', f'*_{r["bench"]}_r0.out'))
        ev = {'greedy': [], 'carousel': []}
        mism = 0
        if lg:
            for ln in open(lg[0]):
                if ln.startswith('tierzk_online'):
                    mm = re.search(r'msm_mismatch=(\d+)', ln)
                    mism += int(mm.group(1)) if mm else 1
                e = re.match(r'^# ev,cfg=online-(greedy|carousel)[^,]*,proof=\d+,slot=\d+,arr_ms=([\d.]+),admit_ms=([\d.]+),'
                             r'join_tile=\d+,done_ms=([\d.]+),take_ms=([\d.]+)', ln)
                if e:
                    ev[e[1]].append((float(e[2]), float(e[5]), float(e[4])))
        ok = r['status'] == 'ok' and r.get('metric_shared', '0') in ('0', '0.0') and mism == 0 and bool(lg)
        runs.append(dict(arm=m[1], k=int(m[2]), rho=m[3], seed=int(m[4]), ok=ok, mism=mism,
                         st=float(r['metric_static_mean_s']), tz=float(r['metric_tierzk_mean_s']),
                         red=float(r['metric_reduction_pct']), ev=ev))
valid = [r for r in runs if r['ok']]
P(f'# E7/E8 SCORE (tierzk_tc). results {RD}; registered {os.path.basename(PRED)} md5 {md5(PRED)[:8]}; '
  f'recal predictions written {recal["written"]} md5 {md5(os.path.join(RD, "pred_rm_recal_full.json"))[:8]}; '
  f'score_e7.py md5 {md5(__file__)[:8]}')
P(f'processes {len(runs)}; valid {len(valid)}; excluded {len(runs) - len(valid)} '
  f'({sum(r["mism"] > 0 for r in runs)} with MSM mismatch)')


def rm_of(arm, k):
    return CFG[f'{arm}_k{k}']['rm']


def cell(arm, k, rho):
    return [r for r in valid if r['arm'] == arm and r['k'] == k and r['rho'] == rho]


def holm(ps):
    idx = sorted(range(len(ps)), key=lambda i: ps[i])
    adj = [0.0] * len(ps)
    run = 0.0
    for j, i in enumerate(idx):
        run = max(run, min(1.0, (len(ps) - j) * ps[i]))
        adj[i] = run
    return adj


# ---------------------------------------------------------------- cells
P('## 1. Cells: reduction static -> TierZK % (median, range, seeds in favour), measured R/M, W and T in ms (static/TierZK)')
CELLS = {}
for arm, ks in (('even', EVEN), ('block', BLOCK), ('pc', [0])):
    for k in ks:
        for rho in RHOS:
            c = cell(arm, k, rho)
            if not c:
                continue
            reds = [r['red'] for r in c]
            Wst, Tst, Wtz, Ttz, pairs = [], [], [], [], []
            for r in c:
                a, b, _ = R.decompose(r['ev']['greedy'])
                x, y, pb = R.decompose(r['ev']['carousel'])
                Wst.append(a); Tst.append(b); Wtz.append(x); Ttz.append(y); pairs += pb
            p = wilcoxon(reds, method='exact').pvalue if len(reds) >= 10 else None
            CELLS[(arm, k, rho)] = dict(n=len(c), med=st.median(reds), lo=min(reds), hi=max(reds),
                                        fav=sum(x > 0 for x in reds), rm=rm_of(arm, k), p=p,
                                        st=st.median([r['st'] for r in c]), tz=st.median([r['tz'] for r in c]),
                                        W_st=st.mean(Wst), T_st=st.mean(Tst), W_tz=st.mean(Wtz), T_tz=st.mean(Ttz),
                                        beta_M=R.ols_slope(pairs) / CFG[f'{arm}_k{k}']['msm_ms'], reds=reds,
                                        seeds=[r['seed'] for r in c])
tested = [key for key, v in CELLS.items() if v['p'] is not None]
for key, a in zip(tested, holm([CELLS[t]['p'] for t in tested])):
    CELLS[key]['p_holm'] = a
for (arm, k, rho), v in CELLS.items():
    ptxt = f'; Wilcoxon p {v["p"]:.2g}, Holm {v["p_holm"]:.2g}' if v['p'] is not None else ''
    P(f'{arm:5s} k={k:2d} rho={rho} R/M {v["rm"]:.3f}: {v["med"]:+.1f} ({v["lo"]:+.1f}..{v["hi"]:+.1f}), '
      f'{v["fav"]}/{v["n"]}; W {v["W_st"]:.0f}/{v["W_tz"]:.0f} T {v["T_st"]:.0f}/{v["T_tz"]:.0f}; '
      f'beta/M {v["beta_M"]:.3f}{ptxt}')


# ---------------------------------------------------------------- P-RM1 crossover
def rmstar(points):
    """points: (R/M, median reduction); the zero crossing of the piecewise-linear curve, scanning from high R/M down."""
    pts = sorted(points, key=lambda t: -t[0])
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        if y0 > 0 >= y1:
            return x0 + (x1 - x0) * (y0 / (y0 - y1)) if y0 != y1 else x0
    return None


P('## 2. P-RM1 crossover R/M* on the even arm (bootstrap 10000, seeds resampled within level)')
rng = random.Random(20261208)
RMS = {}
p1 = True
for rho in RHOS:
    pts = [(CELLS[('even', k, rho)]['rm'], CELLS[('even', k, rho)]['med']) for k in EVEN]
    x = rmstar(pts)
    boots = []
    for _ in range(10000):
        bp = []
        for k in EVEN:
            rs = CELLS[('even', k, rho)]['reds']
            bp.append((CELLS[('even', k, rho)]['rm'], st.median([rs[rng.randrange(len(rs))] for _ in rs])))
        b = rmstar(bp)
        if b is not None:
            boots.append(b)
    boots.sort()
    lo, hi = (boots[int(0.025 * len(boots))], boots[int(0.975 * len(boots)) - 1]) if boots else (None, None)
    model = pred['rmstar'][rho][0]
    one_sign = all(p[1] > 0 for p in pts) or all(p[1] <= 0 for p in pts)
    ok = (x is not None and lo is not None and lo <= model <= hi and not one_sign)
    p1 &= ok
    RMS[rho] = x
    P(f'rho={rho}: measured R/M* {x if x is None else round(x, 3)}, 95% [{lo and round(lo, 3)}, {hi and round(hi, 3)}] '
      f'({len(boots)} of 10000 resamples cross); registered model R/M* {model:.3f}; holds: {ok}')
P(f'P-RM1 {"HOLDS" if p1 else "FAILS"} (per load above)')

# ---------------------------------------------------------------- P-RM2 anchors
P('## 3. P-RM2 anchors')
a0 = all(CELLS[('even', 0, r)]['fav'] == CELLS[('even', 0, r)]['n'] == 5 for r in RHOS)
a24 = all(CELLS[('even', 24, r)]['n'] - CELLS[('even', 24, r)]['fav'] >= 4 for r in RHOS)
for r in RHOS:
    P(f'rho={r}: k=0 TierZK faster {CELLS[("even", 0, r)]["fav"]}/{CELLS[("even", 0, r)]["n"]}; '
      f'k=24 static faster {CELLS[("even", 24, r)]["n"] - CELLS[("even", 24, r)]["fav"]}/{CELLS[("even", 24, r)]["n"]}')
P(f'P-RM2 {"HOLDS" if a0 and a24 else "FAILS"}')

# ---------------------------------------------------------------- P-RM3 model accuracy (recalibrated in the job)
P('## 4. P-RM3 accuracy of the model recalibrated in the job (abs error of each policy mean latency per run)')
pmap = {(c['cfg'], c['rho'], c['seed']): c for c in recal['cells']}
errs = []
for r in valid:
    c = pmap.get((f'{r["arm"]}_k{r["k"]}', r['rho'], r['seed']))
    if c:
        errs += [abs(c['static_s'] / r['st'] - 1) * 100, abs(c['tierzk_s'] / r['tz'] - 1) * 100]
p3 = bool(errs) and st.median(errs) <= 10 and max(errs) <= 25
P(f'errors n={len(errs)}: median {st.median(errs):.1f}%, max {max(errs):.1f}%; P-RM3 {"HOLDS" if p3 else "FAILS"}')

# ---------------------------------------------------------------- P-RM4 mechanism


def spearman(x, y):
    def rk(v):
        o = sorted(range(len(v)), key=lambda i: v[i]); r = [0.0] * len(v)
        i = 0
        while i < len(v):
            j = i
            while j + 1 < len(v) and v[o[j + 1]] == v[o[i]]:
                j += 1
            for t in range(i, j + 1):
                r[o[t]] = (i + j) / 2
            i = j + 1
        return r
    a, b = rk(x), rk(y); ma, mb = st.mean(a), st.mean(b)
    num = sum((p - ma) * (q - mb) for p, q in zip(a, b))
    den = math.sqrt(sum((p - ma) ** 2 for p in a) * sum((q - mb) ** 2 for q in b))
    return num / den if den else float('nan')


P('## 5. P-RM4 mechanism, even arm')
p4 = True
for rho in RHOS:
    cs = [CELLS[('even', k, rho)] for k in EVEN]
    wa = all(c['W_tz'] < c['W_st'] for c in cs)
    sdt = spearman([c['rm'] for c in cs], [c['T_tz'] - c['T_st'] for c in cs])
    sb = spearman([c['rm'] for c in cs], [c['beta_M'] for c in cs])
    ok = wa and sdt < 0 and sb < 0
    p4 &= ok
    P(f'rho={rho}: (a) TierZK wait below static in every cell {wa}; (b) Spearman(R/M, T_tz - T_st) {sdt:+.2f}; '
      f'(c) Spearman(R/M, beta/M) {sb:+.2f}; holds {ok}')
P(f'P-RM4 {"HOLDS" if p4 else "FAILS"}')

# ---------------------------------------------------------------- P-RM5 placement
P('## 6. P-RM5 placement: block minus even reduction, seed pairs pooled over loads')
ps, rows5 = [], []
for k in BLOCK:
    d = []
    for rho in RHOS:
        b = {s: x for s, x in zip(CELLS[('block', k, rho)]['seeds'], CELLS[('block', k, rho)]['reds'])}
        e = {s: x for s, x in zip(CELLS[('even', k, rho)]['seeds'], CELLS[('even', k, rho)]['reds'])}
        d += [b[s] - e[s] for s in b if s in e]
    p = wilcoxon(d, method='exact').pvalue
    ps.append(p); rows5.append((k, d))
adj = holm(ps)
p5a = all(a < 0.05 and st.median(d) > 0 for a, (k, d) in zip(adj, rows5))
for a, p, (k, d) in zip(adj, ps, rows5):
    P(f'k={k}: n={len(d)}, median {st.median(d):+.1f} points ({min(d):+.1f}..{max(d):+.1f}), block larger in '
      f'{sum(x > 0 for x in d)}/{len(d)}; Wilcoxon p {p:.2g}, Holm {a:.2g}')
p5b = True
for rho in RHOS:
    c = CELLS.get(('pc', 0, rho))
    pts = sorted([(CELLS[('even', k, rho)]['rm'], CELLS[('even', k, rho)]['med']) for k in EVEN])
    x = c['rm']
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        if x0 <= x <= x1:
            yi = y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    boots = []
    for _ in range(4000):
        bp = []
        for k in EVEN:
            rs = CELLS[('even', k, rho)]['reds']
            bp.append((CELLS[('even', k, rho)]['rm'], st.median([rs[rng.randrange(len(rs))] for _ in rs])))
        bp.sort()
        for (x0, y0), (x1, y1) in zip(bp, bp[1:]):
            if x0 <= x <= x1:
                boots.append(y0 + (y1 - y0) * (x - x0) / (x1 - x0))
    boots.sort()
    lo, hi = boots[int(0.025 * len(boots))], boots[int(0.975 * len(boots)) - 1]
    inside = lo <= c['med'] <= hi
    p5b &= inside
    P(f'page cache rho={rho}: R/M {x:.3f}, measured {c["med"]:+.1f}; E7 curve there {yi:+.1f}, 95% band '
      f'[{lo:+.1f}, {hi:+.1f}]; inside {inside}')
P(f'P-RM5 block part {"HOLDS" if p5a else "FAILS"}; page-cache part {"HOLDS" if p5b else "FAILS"}')

# ---------------------------------------------------------------- P-RM6 policy choice
P('## 7. P-RM6 policy choice over all E7 and E8 cells (ties: |median| < 1 point)')
rcell = {}
for c in recal['cells']:
    rcell.setdefault((c['cfg'], c['rho']), []).append(c['red'])
rules = {'model C4 (recalibrated)': lambda arm, k, rho: st.median(rcell[(f'{arm}_k{k}', rho)]) > 0,
         'R/M >= measured R/M*': lambda arm, k, rho: RMS[rho] is not None and rm_of(arm, k) >= RMS[rho],
         'R/M >= 1': lambda arm, k, rho: rm_of(arm, k) >= 1}
keys = [(a, k, r) for (a, k, r) in CELLS if a in ('even', 'block')]
for name, f in rules.items():
    right = ties = wrong = 0
    for key in keys:
        v = CELLS[key]
        if abs(v['med']) < 1:
            ties += 1
        elif f(*key) == (v['med'] > 0):
            right += 1
        else:
            wrong += 1
    P(f'{name:26s}: right {right}, wrong {wrong}, ties {ties} of {len(keys)}')

J = {'cells': {f'{a}_{k}_{r}': {kk: vv for kk, vv in v.items() if kk not in ('reds', 'seeds')} for (a, k, r), v in CELLS.items()},
     'rmstar': RMS, 'P': {'RM1': p1, 'RM2': a0 and a24, 'RM3': p3, 'RM4': p4, 'RM5_block': p5a, 'RM5_pc': p5b}}
open(OUT + '.txt', 'w').write('\n'.join(L) + '\n')
json.dump(J, open(OUT + '.json', 'w'), indent=1, default=float)
print('\n'.join(L))
