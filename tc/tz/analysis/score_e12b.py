"""Score E12b (TierZK-PO) against P-O1 to P-O6 (PLAN.md section 2e).
    python3 -I tz/analysis/score_e12b.py <E12b results dir> <pred_e12b_registered.json> <out prefix>
Primary analysis: processes with status ok, shared = 0 and msm_mismatch = 0 in all three policies (st2, TierZK, TierZK-PO).
Reductions: red_po_tz = 100 (1 - PO/TierZK), red_po_st2, red_tz_st2 as written by tz/run/summarize3.py."""
import csv, glob, hashlib, json, os, re, statistics as st, sys
from scipy.stats import wilcoxon, spearmanr
RD, PRED, OUT = sys.argv[1:4]
pred = json.load(open(PRED)); md5 = lambda p: hashlib.md5(open(p, 'rb').read()).hexdigest()
EVEN = [0, 16, 19, 20, 21, 22, 24]; RHOS = ['0.45', '0.65', '0.85']; L = []; P = L.append
runs = []
for f in sorted(glob.glob(os.path.join(RD, '*_on_*_po.csv'))):
    for r in csv.DictReader(open(f)):
        m = re.match(r'^on_even_k(\d+)_r([0-9.]+)_s(\d+)_po$', r['bench'])
        if not m: continue
        lg = glob.glob(os.path.join(RD, 'logs', f'*_{r["bench"]}_r0.out')); mism = 0; npol = 0
        if lg:
            for ln in open(lg[0]):
                if ln.startswith('tierzk_online'):
                    npol += 1; mm = re.search(r'msm_mismatch=(\d+)', ln); mism += int(mm.group(1)) if mm else 1
        ok = r['status'] == 'ok' and r.get('metric_shared', '0') in ('0', '0.0') and mism == 0 and npol == 3
        g = lambda k: float(r.get('metric_' + k) or 'nan')
        runs.append(dict(k=int(m[1]), rho=m[2], seed=int(m[3]), ok=ok, mism=mism, po_tz=g('red_po_tz_pct'),
                         po_st2=g('red_po_st2_pct'), tz_st2=g('red_tz_st2_pct'), ov=g('po_overlap')))
valid = [r for r in runs if r['ok']]
P(f'# E12b SCORE (tierzk_tc). results {RD}; registered {os.path.basename(PRED)} md5 {md5(PRED)[:8]}; score_e12b.py md5 {md5(__file__)[:8]}')
P(f'processes {len(runs)} of 105; valid {len(valid)}; with MSM mismatch {sum(r["mism"] > 0 for r in runs)}; '
  f'POLY overlapping the scan per process: median {st.median([r["ov"] for r in valid]) if valid else float("nan")} of 50')
pO1 = len(runs) == len(valid) == 105; P(f'P-O1 {"HOLDS" if pO1 else "FAILS"}')
C = {}
P('## cells: median reduction (TierZK faster in n) | PO vs TierZK, model alpha 0 and alpha 1 | PO vs st2 | TierZK vs st2')
for k in EVEN:
    for rho in RHOS:
        c = [r for r in valid if r['k'] == k and r['rho'] == rho]
        if not c: continue
        reg = pred[f'even_k{k}_{rho}']
        C[(k, rho)] = dict(rm=reg['rm'], n=len(c), po_tz=st.median([r['po_tz'] for r in c]), po_st2=st.median([r['po_st2'] for r in c]),
                           tz_st2=st.median([r['tz_st2'] for r in c]), a0=st.median(reg['po_tz_a0']), a1=st.median(reg['po_tz_a1']),
                           seeds={r['seed']: r['po_tz'] for r in c})
        v = C[(k, rho)]
        P(f'k={k:2d} rho={rho} R/M {v["rm"]:.3f} n={v["n"]}: PO vs TZ {v["po_tz"]:+6.1f} (model {v["a0"]:+.1f} | {v["a1"]:+.1f}) | '
          f'PO vs st2 {v["po_st2"]:+6.1f} | TZ vs st2 {v["tz_st2"]:+6.1f}')


def holm(ps):
    o = sorted(range(len(ps)), key=lambda i: ps[i]); adj = [0.0] * len(ps); run = 0.0
    for j, i in enumerate(o): run = max(run, min(1.0, (len(ps) - j) * ps[i])); adj[i] = run
    return adj


pool = lambda k: [x for rho in RHOS if (k, rho) in C for x in C[(k, rho)]['seeds'].values()]
P('## P-O2 PO faster than TierZK at k = 19, 20, 21, 22, 24 (pooled pairs, exact one-sided Wilcoxon, Holm)')
K2 = [19, 20, 21, 22, 24]; ps = [wilcoxon(pool(k), alternative='greater', method='exact').pvalue if len(pool(k)) >= 6 else 1.0 for k in K2]
adj = holm(ps)
for k, p, a in zip(K2, ps, adj):
    P(f'k={k}: median {st.median(pool(k)) if pool(k) else float("nan"):+.1f} over {len(pool(k))} pairs, PO faster in {sum(x > 0 for x in pool(k))}; p {p:.3g}, Holm {a:.3g}')
pO2 = all(a < 0.05 for a in adj); P(f'P-O2 {"HOLDS" if pO2 else "FAILS"}')
v0 = pool(0); m0 = st.median(v0) if v0 else float('nan'); pO3 = bool(v0) and -5 <= m0 <= 2
P(f'## P-O3 k = 0: pooled median {m0:+.1f} over {len(v0)} pairs (holds if in [-5, +2]): {"HOLDS" if pO3 else "FAILS"}')
xs = [v['rm'] for v in C.values()]; ys = [v['po_tz'] for v in C.values()]
rs = spearmanr(xs, ys, alternative='less') if len(xs) >= 5 else None
pO4 = bool(rs) and rs.statistic < 0 and rs.pvalue < 0.05
P(f'## P-O4 Spearman(R/M, cell median PO vs TZ) over {len(xs)} cells: rho {rs.statistic if rs else float("nan"):.3f}, '
  f'one-sided p {rs.pvalue if rs else float("nan"):.3g}: {"HOLDS" if pO4 else "FAILS"}')


def cross(pts):
    pts = sorted(pts); return [x0 + (x1 - x0) * (0 - y0) / (y1 - y0) for (x0, y0), (x1, y1) in zip(pts, pts[1:]) if (y0 < 0) != (y1 < 0)]


P('## P-O5 largest zero crossing of the cell medians against st2, per load: TierZK | PO (holds if PO lower or none)')
pO5 = True; RS = {}
for rho in RHOS:
    t = cross([(C[(k, rho)]['rm'], C[(k, rho)]['tz_st2']) for k in EVEN if (k, rho) in C])
    o = cross([(C[(k, rho)]['rm'], C[(k, rho)]['po_st2']) for k in EVEN if (k, rho) in C])
    tm = max(t) if t else None; om = max(o) if o else None
    ok = om is None or (tm is not None and om < tm); pO5 &= ok; RS[rho] = dict(tz=t, po=o)
    P(f'rho={rho}: TierZK {[round(x, 3) for x in t] or "none"} | PO {[round(x, 3) for x in o] or "none"} -> {ok}')
P(f'P-O5 {"HOLDS" if pO5 else "FAILS"}')
inr = sum(min(v['a0'], v['a1']) - 2 <= v['po_tz'] <= max(v['a0'], v['a1']) + 2 for v in C.values())
P(f'## P-O6 (descriptive) cells within the alpha 1 to alpha 0 model range widened by 2 points: {inr} of {len(C)}')
J = {'cells': {f'{k}_{r}': v for (k, r), v in C.items()}, 'rmstar': RS,
     'P': {'O1': pO1, 'O2': pO2, 'O3': pO3, 'O4': pO4, 'O5': pO5, 'O6_in_range': [inr, len(C)]}, 'n_valid': len(valid)}
open(OUT + '.txt', 'w').write('\n'.join(L) + '\n'); json.dump(J, open(OUT + '.json', 'w'), indent=1, default=str); print('\n'.join(L))
