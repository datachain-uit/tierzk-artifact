"""Registered predictions of E12b (PLAN.md 2e): TierZK-PO (POLY on a second stream, binary v13p7 flag po) against TierZK and
against st2 (static batching with the streamed prefetch of E12a), even arm k = 0, 16, 19, 20, 21, 22, 24, the three E7 loads
(lambdas.tsv of job 649) and seeds 101 to 113, with the per-configuration calibration of job 649 (pred_rm_recal_full.json).
TierZK-PO is modelled by tz/model/po_model.py at alpha = 0 (POLY hidden for free) and alpha = 1 (a tile's MSM takes twice as
long while a POLY runs); the measurement is expected between the two. Written before any E12b measurement:
    python3 -I tz/model/pred_e12b.py <out prefix>"""
import json, os, statistics as st, sys, time
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'analysis'))
import tierzk_model_rv as R, po_model as PO  # noqa
import e9p2_static_prefetch as SP  # noqa
R.check_frozen()
E7 = os.path.join(os.path.dirname(os.path.dirname(HERE)), 'results', 'uitgpu', 'E7')
J = json.load(open(os.path.join(E7, 'pred_rm_recal_full.json')))
LAM = {(c, float(r)): float(l) for c, r, l in (x.split() for x in open(os.path.join(E7, 'lambdas.tsv')))}
CFGS = ['even_k0', 'even_k16', 'even_k19', 'even_k20', 'even_k21', 'even_k22', 'even_k24']
SEEDS = (101, 103, 107, 109, 113); RHOS = (0.45, 0.65, 0.85); ALPHAS = (0.0, 1.0); D, S, N = 2, 2, 50
out = []; P = out.append; res = {}
P(f'# E12b REGISTERED PREDICTIONS, written {time.strftime("%Y-%m-%dT%H:%M:%S%z")} before any E12b run; calibration '
  f'pred_rm_recal_full.json md5 {R.md5(os.path.join(E7, "pred_rm_recal_full.json"))[:8]}, po_model.py md5 {R.md5(PO.__file__)[:8]}, '
  f'e9p2_static_prefetch.py md5 {R.md5(SP.__file__)[:8]}, pred_e12b.py md5 {R.md5(os.path.abspath(__file__))[:8]}')
P('# cell: reduction of mean latency (%), median (range) over 5 seeds: TZ vs st2 | PO vs TZ and PO vs st2 at alpha 0 and alpha 1')
for cfg in CFGS:
    C = J['cfg'][cfg]; K = set(C['K'])
    for rho in RHOS:
        lam = LAM[(cfg, rho)]; d = {'tz_st2': []}
        for a in ALPHAS: d[f'po_tz_a{a:g}'] = []; d[f'po_st2_a{a:g}'] = []
        for sd in SEEDS:
            tz, _ = R.online_rv(C['cal_stream'], C['cal_res'], 26, 24, D, S, 'carousel', lam, N, sd, K)
            s2 = SP.static_streamed_prefetch(C['cal_stream'], C['cal_res'], K, lam, sd)
            d['tz_st2'].append(100 * (1 - tz / s2))
            for a in ALPHAS:
                po, _ = PO.online_po(C['cal_stream'], C['cal_res'], 26, 24, D, S, lam, N, sd, K, alpha=a)
                d[f'po_tz_a{a:g}'].append(100 * (1 - po / tz)); d[f'po_st2_a{a:g}'].append(100 * (1 - po / s2))
        res[f'{cfg}_{rho}'] = dict(rm=C['rm'], lam=lam, **d)
        f = lambda v: f'{st.median(v):+6.1f} ({min(v):+.1f}..{max(v):+.1f})'
        P(f'{cfg:9s} rho={rho} R/M {C["rm"]:.3f}: TZ vs st2 {f(d["tz_st2"])} | PO vs TZ a0 {f(d["po_tz_a0"])} a1 {f(d["po_tz_a1"])}'
          f' | PO vs st2 a0 {f(d["po_st2_a0"])} a1 {f(d["po_st2_a1"])}')
def cross(pts):
    pts = sorted(pts); return [x0 + (x1 - x0) * (0 - y0) / (y1 - y0) for (x0, y0), (x1, y1) in zip(pts, pts[1:]) if (y0 < 0) != (y1 < 0)]
P('## R/M* against st2 per load (zero crossings of the cell medians over R/M): TZ | PO alpha 0 | PO alpha 1')
for rho in RHOS:
    row = []
    for key in ('tz_st2', 'po_st2_a0', 'po_st2_a1'):
        c = cross([(res[f'{g}_{rho}']['rm'], st.median(res[f'{g}_{rho}'][key])) for g in CFGS]); res[f'rmstar_{key}_{rho}'] = c
        row.append(', '.join(f'{x:.3f}' for x in c) or 'none')
    P(f'rho={rho}: ' + ' | '.join(row))
P('## PO vs TZ pooled over the three loads (15 seed pairs per level): median at alpha 0 | alpha 1')
for g in CFGS:
    for a in ALPHAS:
        v = [x for rho in RHOS for x in res[f'{g}_{rho}'][f'po_tz_a{a:g}']]; res[f'pool_po_tz_a{a:g}_{g}'] = v
    P(f'{g:9s}: {st.median(res[f"pool_po_tz_a0_{g}"]):+6.1f} | {st.median(res[f"pool_po_tz_a1_{g}"]):+6.1f}  '
      f'(alpha 1: positive in {sum(x > 0 for x in res[f"pool_po_tz_a1_{g}"])}/15)')
pre = sys.argv[1]; open(pre + '.txt', 'w').write('\n'.join(out) + '\n'); json.dump(res, open(pre + '.json', 'w'), indent=1)
print('\n'.join(out)); print(f'txt md5 {R.md5(pre + ".txt")}')
