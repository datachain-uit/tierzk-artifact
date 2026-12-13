"""Registered predictions of experiments E7 and E8 (tierzk_tc), part 1 of E9. Run once, before any E7 or E8 measurement:
    python3 -I tz/model/pred_rm.py <output prefix>     -> <prefix>.txt and <prefix>.json
Frozen model and calibration imported unchanged (md5 checked). Resident tiles: per-call MSM times from the frozen
calibrate() on the P2 kv_off traces (job 161). Page cache (E8): the frozen calibrate() on the P3 c26_off traces (job 171).
Loads are rho times the model's capacity, rounded to 0.01 as in the campaign. Levels are fixed in experiments/PLAN.md
section 2a: E7 evenly spaced k = 0, 10, 14, 16, 19, 20, 21, 22, 24; E8 whole-G1 block k = 16, 20, 22 and page cache k = 0."""
import hashlib, json, os, sys, statistics as st

HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import tierzk_model2 as M            # noqa: E402
import tierzk_model_rv as R          # noqa: E402

R.check_frozen()
IN = os.path.join(os.path.dirname(HERE), 'inputs')
F_RES, F_PC = os.path.join(IN, 'g16_p2_kv_off_x_161.out'), os.path.join(IN, 'g16_p3_c26_off_x_171.out')
cal = json.load(open(os.path.join(HERE, 'calib.json')))
cal_res = M.calibrate([F_RES])
cal_pc = M.calibrate([F_PC])
LGN, LGT, D, S, NARR = 26, 24, 2, 2, 50
G = len(M.ring(LGN, LGT, 5))
SEEDS10 = (101, 103, 107, 109, 113, 127, 131, 137, 139, 149)
RHOS = (0.45, 0.65, 0.85)
EVEN = {0: 5, 10: 5, 14: 5, 16: 10, 19: 10, 20: 10, 21: 10, 22: 5, 24: 5}   # level k: number of seeds
BLOCK = {16: 5, 20: 5, 22: 5}                                               # first k ring positions (H, A, B1, L, then B2)
PC_SEEDS = 5
out = []; P = lambda s='': out.append(s)
J = {'inputs': {f: R.md5(os.path.join(d, f)) for d, f in ((HERE, 'tierzk_model2.py'), (HERE, 'calib.json'),
                                                         (HERE, 'tierzk_model_rv.py'), (HERE, 'pred_rm.py'),
                                                         (IN, os.path.basename(F_RES)), (IN, os.path.basename(F_PC)))}}
P('# E7/E8 REGISTERED PREDICTIONS (tierzk_tc). Frozen model 84e73be3, calib 422ae296; ' +
  ', '.join(f'{k} {v[:8]}' for k, v in J['inputs'].items()))

# 1. R/M, time per proof and capacity for every k
P('## 1. Every residency level k, evenly spaced (even) and as one block from the ring start (block): R/M = reads per pass / MSM per proof')
lev = {}
for kind in ('even', 'block'):
    for k in range(G + 1):
        K = R.resident(G, k) if kind == 'even' else set(range(k)); rm, Rt, Mt = R.r_over_m(cal, cal_res, LGN, LGT, K)
        b1 = R.offline_rv(cal, cal_res, LGN, LGT, D, 1, K); b2 = R.offline_rv(cal, cal_res, LGN, LGT, D, 2, K)
        lev[(kind, k)] = dict(kind=kind, k=k, K=sorted(K), rm=rm, read_ms=Rt, msm_ms=Mt, b1_ms=b1, b2_ms=b2, cap=1000.0 / b2)
        if kind == 'even' or k in BLOCK:
            P(f'  {kind:5s} k={k:2d}  R/M {rm:.3f}  reads {Rt:7.1f} ms  MSM {Mt:7.1f} ms  B=1 {b1:7.1f}  B=2 {b2:7.1f} ms/proof  capacity {1000/b2:.3f}/s')
J['levels'] = {'even': EVEN, 'block': BLOCK, 'page_cache_seeds': PC_SEEDS}
J['by_level'] = {f'{a}_{k}': v for (a, k), v in lev.items() if (a == 'even' and k in EVEN) or (a == 'block' and k in BLOCK)}
P(f'## Levels: even {sorted(EVEN)}, block {sorted(BLOCK)}, page cache k=0')


def cell(c_main, c_res, K, cap, seeds):
    res = []
    for rho in RHOS:
        lam = round(rho * cap, 2); rows = []; pairs = []
        for sd in seeds:
            a, ea = R.online_rv(c_main, c_res, LGN, LGT, D, S, 'static', lam, NARR, sd, K)
            b, eb = R.online_rv(c_main, c_res, LGN, LGT, D, S, 'carousel', lam, NARR, sd, K)
            Wa, Ta, _ = R.decompose(ea); Wb, Tb, pb = R.decompose(eb); pairs += pb
            rows.append(dict(seed=sd, static_s=a, tierzk_s=b, red=100 * (1 - b / a), W_st=Wa, T_st=Ta, W_tz=Wb, T_tz=Tb))
        reds = [r['red'] for r in rows]
        res.append(dict(rho=rho, lam=lam, rows=rows, med=st.median(reds), lo=min(reds), hi=max(reds),
                        favour=sum(x > 0 for x in reds), n=len(reds), beta_ms=R.ols_slope(pairs),
                        W_st=st.mean(r['W_st'] for r in rows), W_tz=st.mean(r['W_tz'] for r in rows),
                        T_st=st.mean(r['T_st'] for r in rows), T_tz=st.mean(r['T_tz'] for r in rows)))
    return res


# 2. Online cells of E7 (even) and E8 (block)
P('## 2. Cells: mean-latency reduction static -> TierZK, median (range) over seeds; wait W and service T in ms; beta/M')
J['E7'] = {}; J['E8_block'] = {}
for kind, grid, store in (('even', EVEN, J['E7']), ('block', BLOCK, J['E8_block'])):
    for k, ns in grid.items():
        L = lev[(kind, k)]; cs = cell(cal, cal_res, set(L['K']), L['cap'], SEEDS10[:ns]); store[str(k)] = cs
        for c in cs:
            P(f'  {kind:5s} k={k:2d} R/M {L["rm"]:.3f} rho={c["rho"]} lambda={c["lam"]:.2f}: {c["med"]:6.1f}% ({c["lo"]:.1f}..{c["hi"]:.1f}) '
              f'TierZK faster {c["favour"]}/{c["n"]}; W {c["W_st"]:.0f}/{c["W_tz"]:.0f}  T {c["T_st"]:.0f}/{c["T_tz"]:.0f} (static/TierZK); '
              f'beta/M {c["beta_ms"] / L["msm_ms"]:.3f}')

# 3. Crossover per load, even arm
P('## 3. Crossover R/M* per load, even arm (piecewise-linear interpolation of the median reduction against R/M)')
J['rmstar'] = {}
for i, rho in enumerate(RHOS):
    pts = sorted((lev[('even', k)]['rm'], J['E7'][str(k)][i]['med']) for k in EVEN)
    cross = [x0 + (x1 - x0) * (0 - y0) / (y1 - y0) for (x0, y0), (x1, y1) in zip(pts, pts[1:]) if (y0 < 0) != (y1 < 0)]
    J['rmstar'][str(rho)] = cross
    P(f'  rho={rho}: R/M* = {", ".join(f"{c:.3f}" for c in cross) if cross else "none in the measured range"}')

# 4. Mechanism trends on the even arm
P('## 4. Mechanism, even arm: service-time difference TierZK - static and TierZK beta/M against R/M (Spearman over levels)')
def spearman(x, y):
    rk = lambda v: [sorted(v).index(a) for a in v]
    rx, ry = rk(x), rk(y); n = len(x); mx, my = sum(rx) / n, sum(ry) / n
    num = sum((a - mx) * (b - my) for a, b in zip(rx, ry)); den = (sum((a - mx) ** 2 for a in rx) * sum((b - my) ** 2 for b in ry)) ** 0.5
    return num / den
J['mechanism'] = {}
for i, rho in enumerate(RHOS):
    ks = sorted(EVEN); rm = [lev[('even', k)]['rm'] for k in ks]
    dT = [J['E7'][str(k)][i]['T_tz'] - J['E7'][str(k)][i]['T_st'] for k in ks]
    bm = [J['E7'][str(k)][i]['beta_ms'] / lev[('even', k)]['msm_ms'] for k in ks]
    wlow = all(J['E7'][str(k)][i]['W_tz'] < J['E7'][str(k)][i]['W_st'] for k in ks)
    J['mechanism'][str(rho)] = dict(W_tz_below_static=wlow, spearman_dT=spearman(rm, dT), spearman_beta=spearman(rm, bm))
    P(f'  rho={rho}: TierZK wait below static at every level: {wlow}; Spearman(R/M, dT) {spearman(rm, dT):+.2f}; Spearman(R/M, beta/M) {spearman(rm, bm):+.2f}')

# 5. Placement: block minus even at the same k (pooled over loads, paired by seed)
P('## 5. Placement: block minus even, same k, pooled over the three loads and the common seeds (points of reduction)')
J['placement'] = {}
for k in BLOCK:
    d = []
    for i in range(len(RHOS)):
        ev = {r['seed']: r['red'] for r in J['E7'][str(k)][i]['rows']}; bl = {r['seed']: r['red'] for r in J['E8_block'][str(k)][i]['rows']}
        d += [bl[s] - ev[s] for s in bl if s in ev]
    J['placement'][str(k)] = dict(median=st.median(d), lo=min(d), hi=max(d), n=len(d), positive=sum(x > 0 for x in d))
    P(f'  k={k}: median {st.median(d):+.1f} ({min(d):+.1f}..{max(d):+.1f}), block larger in {sum(x > 0 for x in d)}/{len(d)} pairs')

# 6. E8 page cache against the even curve
P('## 6. E8 page cache (k = 0), recalibrated from the P3 c26_off traces, against the even curve at the same R/M')
rm_pc, Rt, Mt = R.r_over_m(cal_pc, cal_pc, LGN, LGT, set()); b2 = R.offline_rv(cal_pc, cal_pc, LGN, LGT, D, 2, set())
pc = cell(cal_pc, cal_pc, set(), 1000.0 / b2, SEEDS10[:PC_SEEDS]); J['E8_page_cache'] = dict(rm=rm_pc, b2_ms=b2, cells=pc, offset={})
for i, rho in enumerate(RHOS):
    pts = sorted((lev[('even', k)]['rm'], J['E7'][str(k)][i]['med']) for k in EVEN)
    curve = next((y0 + (y1 - y0) * (rm_pc - x0) / (x1 - x0) for (x0, y0), (x1, y1) in zip(pts, pts[1:]) if x0 <= rm_pc <= x1), float('nan'))
    J['E8_page_cache']['offset'][str(rho)] = pc[i]['med'] - curve
    P(f'  rho={rho} R/M {rm_pc:.3f} lambda={pc[i]["lam"]:.2f}: {pc[i]["med"]:.1f}% ({pc[i]["lo"]:.1f}..{pc[i]["hi"]:.1f}); '
      f'even curve at that R/M {curve:.1f}%; offset {pc[i]["med"] - curve:+.1f} points')

# 7. Policy choice per cell: frozen model (rule C4 as registered here), threshold rules R/M >= R/M*(even) and R/M >= 1
P('## 7. Policy choice per cell (TierZK if predicted faster); threshold rules for comparison')
J['choice'] = {}
for kind, store in (('even', J['E7']), ('block', J['E8_block'])):
    for k, cs in store.items():
        for i, c in enumerate(cs):
            rm = lev[(kind, int(k))]['rm']; star = J['rmstar'][str(RHOS[i])]
            J['choice'][f'{kind}_{k}_{RHOS[i]}'] = dict(model='tierzk' if c['med'] > 0 else 'static',
                                                         rmstar=None if len(star) != 1 else ('tierzk' if rm >= star[0] else 'static'),
                                                         rm1='tierzk' if rm >= 1.0 else 'static')
n_dis = sum(v['model'] != v['rm1'] for v in J['choice'].values())
P(f'  cells {len(J["choice"])}; the R/M >= 1 rule disagrees with the model in {n_dis}')

pre = sys.argv[1] if len(sys.argv) > 1 else 'pred_rm_out'
open(pre + '.txt', 'w').write('\n'.join(out) + '\n'); json.dump(J, open(pre + '.json', 'w'), indent=1)
print('\n'.join(out))
