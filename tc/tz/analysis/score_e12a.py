"""Score E12a against the registered predictions P-F1 to P-F5 (PLAN.md section 2e), by the analysis rules there.
    python3 -I tz/analysis/score_e12a.py <E12a results dir> <pred_e12a_registered.json> <out prefix>
Primary analysis: processes with status ok, shared = 0 and msm_mismatch = 0 in both policies. st2 = static batching with
the streamed prefetch (v13p6); reduction = 100 (1 - TierZK mean / st2 mean). R/M per configuration and the model calibration
are those of the E7 job (results/uitgpu/E7/pred_rm_recal_full.json), as in the registration."""
import csv, glob, hashlib, json, os, random, re, statistics as st, sys
from scipy.stats import wilcoxon
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(HERE, '..', 'model')); sys.path.insert(0, HERE)
import tierzk_model_rv as R  # noqa: E402
import e9p2_static_prefetch as SP  # noqa: E402

RD, PRED, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
E7 = os.path.join(HERE, '..', '..', 'results', 'uitgpu', 'E7')
CFG = json.load(open(os.path.join(E7, 'pred_rm_recal_full.json')))['cfg']
pred = json.load(open(PRED))
EVEN = [0, 16, 19, 20, 21, 22, 24]; BLOCK = [16, 20, 22]; RHOS = ['0.45', '0.65', '0.85']; SEEDS = [101, 103, 107, 109, 113]
L = []; P = L.append
md5 = lambda p: hashlib.md5(open(p, 'rb').read()).hexdigest()

runs = []
for f in sorted(glob.glob(os.path.join(RD, '*_on_*_st2.csv'))):
    for r in csv.DictReader(open(f)):
        m = re.match(r'^on_(even|block)_k(\d+)_r([0-9.]+)_s(\d+)_st2$', r['bench'])
        if not m: continue
        lg = glob.glob(os.path.join(RD, 'logs', f'*_{r["bench"]}_r0.out')); mism = 0; npol = 0
        if lg:
            for ln in open(lg[0]):
                if ln.startswith('tierzk_online'):
                    npol += 1; mm = re.search(r'msm_mismatch=(\d+)', ln); mism += int(mm.group(1)) if mm else 1
        ok = r['status'] == 'ok' and r.get('metric_shared', '0') in ('0', '0.0') and mism == 0 and npol == 2
        runs.append(dict(arm=m[1], k=int(m[2]), rho=m[3], seed=int(m[4]), lam=float(r['param_lam']), ok=ok, mism=mism,
                         s2=float(r['metric_static_mean_s'] or 'nan'), tz=float(r['metric_tierzk_mean_s'] or 'nan'),
                         red=float(r['metric_reduction_pct'] or 'nan')))
valid = [r for r in runs if r['ok']]
P(f'# E12a SCORE (tierzk_tc). results {RD}; registered {os.path.basename(PRED)} md5 {md5(PRED)[:8]}; score_e12a.py md5 {md5(__file__)[:8]}')
P(f'processes {len(runs)} of 150; valid {len(valid)}; excluded {len(runs) - len(valid)} ({sum(r["mism"] > 0 for r in runs)} with MSM mismatch)')

CELLS = {}
for arm, ks in (('even', EVEN), ('block', BLOCK)):
    for k in ks:
        for rho in RHOS:
            c = sorted([r for r in valid if r['arm'] == arm and r['k'] == k and r['rho'] == rho], key=lambda r: r['seed'])
            reds = [r['red'] for r in c]
            CELLS[(arm, k, rho)] = dict(rm=CFG[f'{arm}_k{k}']['rm'], n=len(c), reds=reds, seeds=[r['seed'] for r in c],
                                        med=st.median(reds) if reds else float('nan'), fav=sum(x > 0 for x in reds),
                                        reg=pred[f'{arm}_k{k}_{rho}']['med_st2'])
P('## 1. cells: reduction of TierZK against st2 (median over seeds, TierZK faster in n), registered model median')
for (arm, k, rho), v in CELLS.items():
    P(f'{arm:5s} k={k:2d} rho={rho} R/M {v["rm"]:.3f}: {v["med"]:+6.1f}% ({v["fav"]}/{v["n"]}); model {v["reg"]:+6.1f}%')

P('## 2. P-F1 anchors')
a0 = all(CELLS[('even', 0, r)]['fav'] == CELLS[('even', 0, r)]['n'] == 5 for r in RHOS)
a24 = all(CELLS[('even', 24, r)]['n'] - CELLS[('even', 24, r)]['fav'] >= 4 for r in RHOS)
for r in RHOS:
    P(f'rho={r}: k=0 TierZK faster {CELLS[("even", 0, r)]["fav"]}/{CELLS[("even", 0, r)]["n"]}; '
      f'k=24 st2 faster {CELLS[("even", 24, r)]["n"] - CELLS[("even", 24, r)]["fav"]}/{CELLS[("even", 24, r)]["n"]}')
pf1 = a0 and a24; P(f'P-F1 {"HOLDS" if pf1 else "FAILS"}')


def rmstar(points):   # as score_e7.py: zero crossing scanning from high R/M down
    pts = sorted(points, key=lambda t: -t[0])
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        if y0 > 0 >= y1: return x0 + (x1 - x0) * (y0 / (y0 - y1)) if y0 != y1 else x0
    return None


P('## 3. P-F2 crossover R/M* of the even arm against st2 (bootstrap 10000, seeds resampled within level)')
rng = random.Random(20261211); RMS = {}; pf2 = True
for rho in RHOS:
    pts = [(CELLS[('even', k, rho)]['rm'], CELLS[('even', k, rho)]['med']) for k in EVEN if CELLS[('even', k, rho)]['n']]
    x = rmstar(pts); boots = []
    for _ in range(10000):
        bp = []
        for k in EVEN:
            rs = CELLS[('even', k, rho)]['reds']
            if rs: bp.append((CELLS[('even', k, rho)]['rm'], st.median([rs[rng.randrange(len(rs))] for _ in rs])))
        b = rmstar(bp)
        if b is not None: boots.append(b)
    boots.sort(); lo, hi = (boots[int(.025 * len(boots))], boots[int(.975 * len(boots)) - 1]) if boots else (None, None)
    model = pred[f'rmstar_st2_{rho}'][0]; ok = x is not None and lo is not None and lo <= model <= hi
    pf2 &= ok; RMS[rho] = x
    P(f'rho={rho}: measured R/M* {x if x is None else round(x, 3)}, 95% [{lo and round(lo, 3)}, {hi and round(hi, 3)}] '
      f'({len(boots)} of 10000 resamples cross); registered {model:.3f}; holds: {ok}')
P(f'P-F2 {"HOLDS" if pf2 else "FAILS"}')


def holm(ps):
    o = sorted(range(len(ps)), key=lambda i: ps[i]); adj = [0.0] * len(ps); m = len(ps); run = 0.0
    for j, i in enumerate(o): run = max(run, min(1.0, (m - j) * ps[i])); adj[i] = run
    return adj


P('## 4. P-F3 placement: block minus even reduction, 15 seed pairs pooled over loads, exact Wilcoxon, Holm over k = 20, 22')
D = {}
for k in BLOCK:
    d = []
    for rho in RHOS:
        e = dict(zip(CELLS[('even', k, rho)]['seeds'], CELLS[('even', k, rho)]['reds']))
        b = dict(zip(CELLS[('block', k, rho)]['seeds'], CELLS[('block', k, rho)]['reds']))
        d += [b[s] - e[s] for s in SEEDS if s in e and s in b]
    D[k] = d
ps = [wilcoxon(D[k], method='exact', alternative='greater').pvalue if len(D[k]) >= 6 else 1.0 for k in (20, 22)]
adj = holm(ps); pos = all(a < 0.05 for a in adj)
for k, p, a in zip((20, 22), ps, adj):
    P(f'k={k}: median {st.median(D[k]):+.1f} points over {len(D[k])} pairs, block larger in {sum(x > 0 for x in D[k])}; p {p:.3g}, Holm {a:.3g}')
k16 = abs(st.median(D[16])) <= 3 if D[16] else False
P(f'k=16: median {st.median(D[16]) if D[16] else float("nan"):+.1f} points over {len(D[16])} pairs (within 3 of zero: {k16})')
pf3 = pos and k16; P(f'P-F3 {"HOLDS" if pf3 else "FAILS"}')

P('## 5. P-F4 accuracy of the registered model (abs error of each policy mean latency per process)')
errs = []
for r in valid:
    C = CFG[f'{r["arm"]}_k{r["k"]}']; K = set(C['K'])
    s2 = SP.static_streamed_prefetch(C['cal_stream'], C['cal_res'], K, r['lam'], r['seed'])
    tz, _ = R.online_rv(C['cal_stream'], C['cal_res'], 26, 24, 2, 2, 'carousel', r['lam'], 50, r['seed'], K)
    errs += [abs(s2 / r['s2'] - 1) * 100, abs(tz / r['tz'] - 1) * 100]
pf4 = bool(errs) and st.median(errs) <= 10 and max(errs) <= 25
P(f'errors n={len(errs)}: median {st.median(errs):.1f}%, max {max(errs):.1f}%; P-F4 {"HOLDS" if pf4 else "FAILS"}')

P('## 6. P-F5 policy choice (model picks TierZK where its registered median reduction is positive; ties: |median| < 1 point)')
right = wrong = ties = 0; wl = []
for key, v in CELLS.items():
    if not v['n']: continue
    if abs(v['med']) < 1: ties += 1
    elif (v['reg'] > 0) == (v['med'] > 0): right += 1
    else: wrong += 1; wl.append(f'{key[0]}_k{key[1]}_{key[2]}')
pf5 = wrong <= 2
P(f'right {right}, wrong {wrong} {wl}, ties {ties} of {sum(1 for v in CELLS.values() if v["n"])}; P-F5 {"HOLDS" if pf5 else "FAILS"}')

J = {'cells': {f'{a}_k{k}_{r}': {kk: vv for kk, vv in v.items() if kk != 'reds'} for (a, k, r), v in CELLS.items()},
     'rmstar': RMS, 'place': {str(k): D[k] for k in D}, 'P': {'F1': pf1, 'F2': pf2, 'F3': pf3, 'F4': pf4, 'F5': pf5},
     'n_valid': len(valid), 'n_runs': len(runs)}
open(OUT + '.txt', 'w').write('\n'.join(L) + '\n'); json.dump(J, open(OUT + '.json', 'w'), indent=1, default=float)
print('\n'.join(L))
