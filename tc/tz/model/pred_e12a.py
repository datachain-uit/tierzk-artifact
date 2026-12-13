"""Registered predictions of E12a (PROPOSED, not yet approved): static batching whose warm prefetch reads the first D
streamed tiles (fair static, 'st2') against TierZK, at the E7/E8 configurations and loads (lambdas.tsv of job 649), with
the per-configuration calibration that job 649 wrote before its first online process (pred_rm_recal_full.json).
Written before any E12a measurement:  python3 -I tz/model/pred_e12a.py <out prefix>"""
import hashlib, json, os, statistics as st, sys, time
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'analysis'))
import tierzk_model_rv as R  # noqa
import e9p2_static_prefetch as SP  # noqa
R.check_frozen()
E7 = os.path.join(os.path.dirname(os.path.dirname(HERE)), 'results', 'uitgpu', 'E7')
J = json.load(open(os.path.join(E7, 'pred_rm_recal_full.json')))
LAM = {(c, float(r)): float(l) for c, r, l in (x.split() for x in open(os.path.join(E7, 'lambdas.tsv')))}
CFGS = ['even_k0', 'even_k16', 'even_k19', 'even_k20', 'even_k21', 'even_k22', 'even_k24', 'block_k16', 'block_k20', 'block_k22']
SEEDS = (101, 103, 107, 109, 113); RHOS = (0.45, 0.65, 0.85); D, S, N = 2, 2, 50
out = []; P = out.append; res = {}
P(f'# E12a REGISTERED PREDICTIONS (proposed experiment), written {time.strftime("%Y-%m-%dT%H:%M:%S%z")} before any E12a run; '
  f'calibration pred_rm_recal_full.json md5 {R.md5(os.path.join(E7, "pred_rm_recal_full.json"))[:8]}, '
  f'e9p2_static_prefetch.py md5 {R.md5(SP.__file__)[:8]}, pred_e12a.py md5 {R.md5(os.path.abspath(__file__))[:8]}')
P('# cell: reduction TierZK vs st2 (fair static) median (range) over 5 seeds; and vs st (as built, E7 policy) for reference')
for cfg in CFGS:
    C = J['cfg'][cfg]; K = set(C['K'])
    for rho in RHOS:
        lam = LAM[(cfg, rho)]; a = []; b = []
        for sd in SEEDS:
            st0, _ = R.online_rv(C['cal_stream'], C['cal_res'], 26, 24, D, S, 'static', lam, N, sd, K)
            tz, _ = R.online_rv(C['cal_stream'], C['cal_res'], 26, 24, D, S, 'carousel', lam, N, sd, K)
            st2 = SP.static_streamed_prefetch(C['cal_stream'], C['cal_res'], K, lam, sd)
            a.append(100 * (1 - tz / st2)); b.append(100 * (1 - tz / st0))
        res[f'{cfg}_{rho}'] = dict(rm=C['rm'], lam=lam, red_st2=a, red_st=b, med_st2=st.median(a), med_st=st.median(b))
        P(f'{cfg:9s} rho={rho} R/M {C["rm"]:.3f} lam {lam:.2f}: vs st2 {st.median(a):+6.1f} ({min(a):+.1f}..{max(a):+.1f}) | vs st {st.median(b):+6.1f}')
def cross(pts):
    pts = sorted(pts); return [x0 + (x1 - x0) * (0 - y0) / (y1 - y0) for (x0, y0), (x1, y1) in zip(pts, pts[1:]) if (y0 < 0) != (y1 < 0)]
P('## R/M* of the even arm against st2, per load')
for rho in RHOS:
    c = cross([(res[f'{g}_{rho}']['rm'], res[f'{g}_{rho}']['med_st2']) for g in CFGS if g.startswith('even')])
    res[f'rmstar_st2_{rho}'] = c; P(f'rho={rho}: {", ".join(f"{x:.3f}" for x in c) or "none"}')
P('## block minus even against st2, k = 16, 20, 22 (median of seed pairs pooled over loads)')
for k in (16, 20, 22):
    d = [bb - ee for rho in RHOS for bb, ee in zip(res[f'block_k{k}_{rho}']['red_st2'], res[f'even_k{k}_{rho}']['red_st2'])]
    res[f'place_st2_{k}'] = d; P(f'k={k}: median {st.median(d):+.1f} ({min(d):+.1f}..{max(d):+.1f}), block larger in {sum(x > 0 for x in d)}/{len(d)}')
pre = sys.argv[1]; open(pre + '.txt', 'w').write('\n'.join(out) + '\n'); json.dump(res, open(pre + '.json', 'w'), indent=1)
print('\n'.join(out)); print(f'txt md5 {R.md5(pre + ".txt")} json md5 {R.md5(pre + ".json")}')
