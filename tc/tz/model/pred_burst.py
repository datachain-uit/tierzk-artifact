"""Registered predictions of experiment E10 (tierzk_tc, PLAN.md 2c): bursty arrivals at the two anchors of E7.
    python3 -I tz/model/pred_burst.py <E7 recal json> <output prefix>   -> <prefix>.txt and <prefix>.json
The model is the per-tile extension (tierzk_model_rv.py) of the frozen tierzk_model2.py (md5 checked), with the
calibration the E7 job wrote before its first online process (pred_rm_recal_full.json: per configuration the streamed and
resident calibrations of the frozen calibrate() on the E7 offline traces, and the loads). Only the arrival generator
differs from the E7 predictions: H2 gaps with CV2 = 4 (burst.py, the sequence of binary v13p5 with TZ_ARRCV2=4). The same
cells with Poisson arrivals (CV2 = 1) are the E7 predictions, recomputed here for the paired comparison.
"""
import hashlib, json, os, statistics as st, sys

HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import tierzk_model_rv as R          # noqa: E402
import burst                         # noqa: E402

R.check_frozen()
src, pre = sys.argv[1], sys.argv[2]
REC = json.load(open(src))
CFGS = ('even_k0', 'even_k24')
RHOS = ('0.45', '0.65', '0.85')
SEEDS = (101, 103, 107, 109, 113)
CV2 = 4.0
NARR, D, S = 50, 2, 2
md5 = lambda p: hashlib.md5(open(p, 'rb').read()).hexdigest()
lam = {(c['cfg'], c['rho']): c['lam'] for c in REC['cells']}
J = {'inputs': {'recal_json': [os.path.basename(src), md5(src)],
                **{f: md5(os.path.join(HERE, f)) for f in ('tierzk_model2.py', 'calib.json', 'tierzk_model_rv.py', 'burst.py', 'pred_burst.py')}},
     'cv2': CV2, 'seeds': SEEDS, 'cells': []}
out = []; P = out.append
P(f'# E10 REGISTERED PREDICTIONS (tierzk_tc). H2 arrivals CV2 = {CV2}, {NARR} proofs, S = {S}, D = {D}; calibration and loads of the E7 job '
  f'({os.path.basename(src)} md5 {J["inputs"]["recal_json"][1][:8]}, written {REC.get("written")}); ' +
  ', '.join(f'{k} {v[:8]}' for k, v in J['inputs'].items() if k != 'recal_json'))
P('# Reduction = 1 - TierZK mean / static mean (percent), per seed. W = mean wait (take - arrival), T = mean service (done - take), seconds.')
for cfg in CFGS:
    C = REC['cfg'][cfg]; K = set(C['K'])
    for rho in RHOS:
        l = lam[(cfg, rho)]; rows = []
        for sd in SEEDS:
            r = {}
            for cv2 in (1.0, CV2):
                with burst.using(cv2):
                    a, ea = R.online_rv(C['cal_stream'], C['cal_res'], 26, 24, D, S, 'static', l, NARR, sd, K)
                    b, eb = R.online_rv(C['cal_stream'], C['cal_res'], 26, 24, D, S, 'carousel', l, NARR, sd, K)
                wa, ta, _ = R.decompose(ea); wb, tb, _ = R.decompose(eb)
                r[cv2] = dict(static_s=a, tierzk_s=b, red=100.0 * (1 - b / a), W_static_s=wa / 1000, T_static_s=ta / 1000,
                              W_tierzk_s=wb / 1000, T_tierzk_s=tb / 1000)
            rows.append(dict(cfg=cfg, rho=rho, seed=sd, lam=l, rm=C['rm'], poisson=r[1.0], burst=r[CV2]))
        J['cells'] += rows
        rb = [x['burst']['red'] for x in rows]; rp = [x['poisson']['red'] for x in rows]
        P(f'  {cfg:8s} R/M {C["rm"]:.2f} rho={rho} lambda={l:.2f}: CV2=4 reduction median {st.median(rb):6.1f}% ({min(rb):6.1f}..{max(rb):6.1f}), '
          f'TierZK faster in {sum(v > 0 for v in rb)}/5 | Poisson (E7 cells) {st.median(rp):6.1f}% ({min(rp):6.1f}..{max(rp):6.1f}) | '
          f'burst minus Poisson, median of seed pairs {st.median([b - p for b, p in zip(rb, rp)]):+6.1f} points | '
          f'static mean {st.median([x["burst"]["static_s"] for x in rows]):5.2f} s, TierZK {st.median([x["burst"]["tierzk_s"] for x in rows]):5.2f} s')
for cfg in CFGS:
    rows = [x for x in J['cells'] if x['cfg'] == cfg]
    wl = sum(x['burst']['W_tierzk_s'] < x['burst']['W_static_s'] for x in rows); tl = sum(x['burst']['T_tierzk_s'] > x['burst']['T_static_s'] for x in rows)
    P(f'  {cfg}: over the 15 cells with CV2=4, TierZK waits less than static in {wl}/15 and is served longer in {tl}/15')
    J[f'mechanism_{cfg}'] = dict(W_tierzk_below=wl, T_tierzk_above=tl)
P('pred_burst_ok=1')
open(pre + '.txt', 'w').write('\n'.join(out) + '\n'); json.dump(J, open(pre + '.json', 'w'), indent=1)
print('\n'.join(out))
