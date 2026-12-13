"""Score E10 (H2 arrivals, CV2 = 4) against P-B1 to P-B6 (PLAN.md section 2c).

    python3 -I tz/analysis/score_e10.py <E10 dir> <E7 dir> <out prefix>
Primary analysis: status ok, shared = 0, msm_mismatch = 0. The paired reference is the E7 Poisson process with the
same configuration, load and seed.
"""
import csv
import glob
import hashlib
import json
import os
import re
import statistics as st
import sys

from scipy.stats import wilcoxon

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'model'))
import tierzk_model_rv as R  # noqa: E402

D10, D7, OUT = sys.argv[1:4]
L = []
P = L.append


def md5(p):
    return hashlib.md5(open(p, 'rb').read()).hexdigest()


def load(d, pat):
    out = {}
    for f in sorted(glob.glob(os.path.join(d, '*_on_*.csv'))):
        for r in csv.DictReader(open(f)):
            m = re.match(pat, r['bench'])
            if not m:
                continue
            lg = glob.glob(os.path.join(d, 'logs', f'*_{r["bench"]}_r0.out'))
            ev = {'greedy': [], 'carousel': []}
            mism = 0
            for ln in open(lg[0]) if lg else []:
                if ln.startswith('tierzk_online'):
                    mm = re.search(r'msm_mismatch=(\d+)', ln)
                    mism += int(mm.group(1)) if mm else 1
                e = re.match(r'^# ev,cfg=online-(greedy|carousel)[^,]*,proof=\d+,slot=\d+,arr_ms=([\d.]+),admit_ms=([\d.]+),'
                             r'join_tile=\d+,done_ms=([\d.]+),take_ms=([\d.]+)', ln)
                if e:
                    ev[e[1]].append((float(e[2]), float(e[5]), float(e[4])))
            ok = (r['status'] == 'ok' and r.get('metric_shared', '0') in ('0', '0.0') and mism == 0 and bool(lg))
            out[(f'even_k{m[1]}', m[2], int(m[3]))] = dict(ok=ok, st=float(r['metric_static_mean_s']),
                                                           tz=float(r['metric_tierzk_mean_s']),
                                                           red=float(r['metric_reduction_pct']), ev=ev,
                                                           arr=r.get('metric_arr_diff_ms', ''))
    return out


B = load(D10, r'^on_even_k(\d+)_r([0-9.]+)_s(\d+)_cv4$')
Pn = load(D7, r'^on_even_k(0|24)_r([0-9.]+)_s(\d+)$')
pred = json.load(open(os.path.join(D10, 'pred_burst_job_full.json')))
pc = {(c['cfg'], c['rho'], c['seed']): c for c in pred['cells']}
reg = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'e10', 'pred_burst_registered.txt')
P(f'# E10 SCORE (tierzk_tc). {D10}; registered predictions md5 {md5(reg)[:8]}, job recomputation '
  f'{md5(os.path.join(D10, "pred_burst_job_full.txt"))[:8]}; score_e10.py md5 {md5(__file__)[:8]}')
valid = {k: v for k, v in B.items() if v['ok']}
P(f'processes {len(B)}; valid {len(valid)}; arrival check max |diff| ms: '
  f'{max(float(v["arr"]) for v in B.values() if v["arr"] not in ("", None)):.3f}')
P('## Cells: reduction with CV2 = 4 (median, range, TierZK faster), Poisson E7 reduction, burst minus Poisson (median of seed pairs), W and T s (static/TierZK)')
res = {}
for cfg in ('even_k0', 'even_k24'):
    for rho in ('0.45', '0.65', '0.85'):
        ks = sorted(k for k in valid if k[0] == cfg and k[1] == rho)
        reds = [valid[k]['red'] for k in ks]
        pois = [Pn[k]['red'] for k in ks if k in Pn and Pn[k]['ok']]
        diff = [valid[k]['red'] - Pn[k]['red'] for k in ks if k in Pn and Pn[k]['ok']]
        W = [(R.decompose(valid[k]['ev']['greedy']), R.decompose(valid[k]['ev']['carousel'])) for k in ks]
        res[(cfg, rho)] = dict(reds=reds, diff=diff, fav=sum(x > 0 for x in reds), n=len(reds), W=W, keys=ks)
        P(f'{cfg:8s} rho={rho}: {st.median(reds):+.1f} ({min(reds):+.1f}..{max(reds):+.1f}), {sum(x > 0 for x in reds)}/{len(reds)}; '
          f'Poisson {st.median(pois):+.1f}; burst - Poisson {st.median(diff):+.1f} points; '
          f'W {st.mean(a[0] for a, _ in W) / 1000:.2f}/{st.mean(b[0] for _, b in W) / 1000:.2f} '
          f'T {st.mean(a[1] for a, _ in W) / 1000:.2f}/{st.mean(b[1] for _, b in W) / 1000:.2f}')
b1 = all(res[('even_k0', r)]['fav'] == res[('even_k0', r)]['n'] == 5 for r in ('0.45', '0.65', '0.85'))
b2 = all(res[('even_k24', r)]['n'] - res[('even_k24', r)]['fav'] >= 4 for r in ('0.45', '0.65', '0.85'))
errs = []
for k, v in valid.items():
    c = pc.get(k)
    if c:
        errs += [abs(c['burst']['static_s'] / v['st'] - 1) * 100, abs(c['burst']['tierzk_s'] / v['tz'] - 1) * 100]
b3 = st.median(errs) <= 10 and max(errs) <= 25
b4 = all(abs(st.median(res[('even_k0', r)]['diff'])) <= 5 for r in ('0.45', '0.65', '0.85'))
d5 = res[('even_k24', '0.65')]['diff'] + res[('even_k24', '0.85')]['diff']
p5 = wilcoxon(d5, method='exact').pvalue
b5 = p5 < 0.05 and st.median(d5) > 0
b6a = all(b[0] < a[0] for r in ('0.45', '0.65', '0.85') for a, b in res[('even_k0', r)]['W'])
b6b = all(b[1] > a[1] for r in ('0.45', '0.65', '0.85') for a, b in res[('even_k24', r)]['W'])
n6a = sum(b[0] < a[0] for r in ('0.45', '0.65', '0.85') for a, b in res[('even_k0', r)]['W'])
n6b = sum(b[1] > a[1] for r in ('0.45', '0.65', '0.85') for a, b in res[('even_k24', r)]['W'])
P('## Predictions')
P(f'P-B1 k=0 TierZK faster 5/5 at every load: {"HOLDS" if b1 else "FAILS"}')
P(f'P-B2 k=24 static faster in at least 4/5 at every load: {"HOLDS" if b2 else "FAILS"}')
P(f'P-B3 model accuracy n={len(errs)}: median {st.median(errs):.1f}%, max {max(errs):.1f}%: {"HOLDS" if b3 else "FAILS"}')
P(f'P-B4 k=0 burst - Poisson within 5 points at every load: {"HOLDS" if b4 else "FAILS"}')
P(f'P-B5 k=24 loads 0.65, 0.85: n={len(d5)}, median {st.median(d5):+.1f} points ({min(d5):+.1f}..{max(d5):+.1f}), '
  f'higher in {sum(x > 0 for x in d5)}/{len(d5)}, exact Wilcoxon p {p5:.2g}: {"HOLDS" if b5 else "FAILS"}')
P(f'P-B6 k=0 TierZK waits less in {n6a}/15, k=24 TierZK served longer in {n6b}/15: {"HOLDS" if b6a and b6b else "FAILS"}')
open(OUT + '.txt', 'w').write('\n'.join(L) + '\n')
json.dump({'P': {'B1': b1, 'B2': b2, 'B3': b3, 'B4': b4, 'B5': b5, 'B6': b6a and b6b}}, open(OUT + '.json', 'w'))
print('\n'.join(L))
