"""E9 part 2 (PLAN.md 2a, after E7 and E8 were scored): factor analysis with the per-tile model, labelled MODEL ANALYSIS.
Calibration: the job's own recalibration of E7 (pred_rm_recal_full.json): streamed tiles from even_k0, resident tiles from
even_k24, POLY per proof from even_k0. No measured online number is used to fit anything here.
    python3 -I tz/analysis/e9_part2.py results/uitgpu/E7/pred_rm_recal_full.json results/model/E9p2/e9p2
Factors (one at a time from the base): placement of the streamed tiles (even, block-first = H,A,B1,L resident first,
block-last = streamed tiles at the ring start), equal MSM cost per byte for G2, POLY = 0, streamed MSM time equal to resident
MSM time (no transfer coupling), S = 1..4. Output per factor: reduction static -> TierZK per k and load, R/M* per load,
and the wait/service split (W, T) per cell."""
import copy, json, os, sys, statistics as st
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'model'))
import tierzk_model2 as M, tierzk_model_rv as R  # noqa
R.check_frozen()
J = json.load(open(sys.argv[1])); PRE = sys.argv[2]
CS = J['cfg']['even_k0']['cal_stream']; CR = J['cfg']['even_k24']['cal_res']
G = 24; D = 2; NARR = 50; SEEDS = (101, 103, 107, 109, 113); RHOS = (0.45, 0.65, 0.85)

def placement(kind, k):
    if kind == 'even': return R.resident(G, k)
    if kind == 'block_first': return set(range(k))
    if kind == 'block_last': return set(range(G - k, G))
    raise ValueError(kind)

def run(cs, cr, kind, k, S, rho):
    K = placement(kind, k); rm, Rt, Mt = R.r_over_m(cs, cr, 26, 24, K)
    cap = 1000.0 / R.offline_rv(cs, cr, 26, 24, D, S, K); lam = round(rho * cap, 3)   # load relative to the capacity at B = S
    red = []; W = [0, 0]; T = [0, 0]
    for sd in SEEDS:
        a, ea = R.online_rv(cs, cr, 26, 24, D, S, 'static', lam, NARR, sd, K)
        b, eb = R.online_rv(cs, cr, 26, 24, D, S, 'carousel', lam, NARR, sd, K)
        wa, ta, _ = R.decompose(ea); wb, tb, _ = R.decompose(eb)
        red.append(100 * (1 - b / a)); W[0] += wa; W[1] += wb; T[0] += ta; T[1] += tb
    n = len(SEEDS)
    return dict(rm=rm, red=st.median(red), W_st=W[0] / n, W_tz=W[1] / n, T_st=T[0] / n, T_tz=T[1] / n)

def factor(name):
    cs, cr = copy.deepcopy(CS), copy.deepcopy(CR); S = 2
    if name == 'g2_per_byte_as_g1':   # B2 (component 4) costs per byte what the G1 components cost
        for c in (cs, cr):
            g1 = st.mean(c['g'][j]['points']['24'] for j in ('0', '1', '2')); c['g']['4']['points']['24'] = g1
    if name == 'poly0':
        cs['poly_ms'] = 0.0; cr['poly_ms'] = 0.0
    if name == 'no_transfer_coupling':  # streamed MSM as fast as resident MSM
        for j in cs['g']: cs['g'][j]['points']['24'] = cr['g'][j]['points']['24']
    if name.startswith('S'): S = int(name[1:])
    return cs, cr, S

def crossings(pts):
    pts = sorted(pts)
    return [x0 + (x1 - x0) * (0 - y0) / (y1 - y0) for (x0, y0), (x1, y1) in zip(pts, pts[1:]) if (y0 < 0) != (y1 < 0)]

FACTORS = ['base', 'g2_per_byte_as_g1', 'poly0', 'no_transfer_coupling', 'S1', 'S3', 'S4']
KS = list(range(0, 25, 2)) + [19, 21, 23]
out = []; P = out.append; RES = {}
P('# E9 PART 2 (MODEL ANALYSIS, not measurement). Calibration: job recalibration of E7 (streamed even_k0, resident even_k24); '
  f'seeds {SEEDS}, loads {RHOS}, n={NARR} arrivals, D={D}')
for f in FACTORS:
    cs, cr, S = factor(f); RES[f] = {}
    for kind in ('even', 'block_first', 'block_last'):
        if f != 'base' and kind == 'block_last' and not f.startswith('g2'): pass
        for rho in RHOS:
            cells = {k: run(cs, cr, kind, k, S, rho) for k in sorted(set(KS))}
            RES[f][f'{kind}_{rho}'] = cells
            cr_ = crossings([(c['rm'], c['red']) for c in cells.values()])
            P(f'{f:22s} {kind:11s} rho={rho}: R/M* {", ".join(f"{x:.2f}" for x in cr_) or "none"}; '
              + ' '.join(f'k{k}:{c["red"]:+.1f}' for k, c in sorted(cells.items()) if k in (0, 8, 12, 16, 20, 22, 24)))
    print(out[-1], flush=True)
json.dump(RES, open(PRE + '.json', 'w'), indent=1); open(PRE + '.txt', 'w').write('\n'.join(out) + '\n')
print('\n'.join(out))
