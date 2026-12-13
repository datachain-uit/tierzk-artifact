"""E9 part 2 add-on (MODEL ANALYSIS): R/M* of the even and block arms against the as-built static batching and against
static batching with streamed-tile prefetch; also the POLY-free bound for each.
    python3 -I tz/analysis/e9p2_fair_crossover.py > results/model/E9p2/fair_crossover.txt"""
import copy, os, sys, statistics as st
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'model'))
import tierzk_model_rv as R  # noqa
import e9p2_static_prefetch as SP  # noqa
G, D, S, N = 24, 2, 2, 50
def Kf(kind, k): return R.resident(G, k) if kind == 'even' else set(range(k))
def cross(pts):
    pts = sorted(pts); return [x0 + (x1 - x0) * (0 - y0) / (y1 - y0) for (x0, y0), (x1, y1) in zip(pts, pts[1:]) if (y0 < 0) != (y1 < 0)]
print('# MODEL: R/M* per load; static as built | static with streamed-tile prefetch; POLY as measured and POLY = 0')
for poly in ('measured', 'zero'):
    cs, cr = copy.deepcopy(SP.CS), copy.deepcopy(SP.CR)
    if poly == 'zero': cs['poly_ms'] = cr['poly_ms'] = 0.0
    for kind in ('even', 'block'):
        for rho in (0.45, 0.65, 0.85):
            a = []; b = []
            for k in list(range(0, 25, 2)) + [19, 21, 23]:
                KK = Kf(kind, k); rm = R.r_over_m(cs, cr, 26, 24, KK)[0]; lam = round(rho * 1000 / R.offline_rv(cs, cr, 26, 24, D, 2, KK), 3)
                g0 = []; g1 = []
                for sd in SP.SEEDS:
                    s0, _ = R.online_rv(cs, cr, 26, 24, D, S, 'static', lam, N, sd, KK); tz, _ = R.online_rv(cs, cr, 26, 24, D, S, 'carousel', lam, N, sd, KK)
                    s1 = SP.static_streamed_prefetch(cs, cr, KK, lam, sd); g0.append(100 * (1 - tz / s0)); g1.append(100 * (1 - tz / s1))
                a.append((rm, st.median(g0))); b.append((rm, st.median(g1)))
            f = lambda c: ', '.join(f'{x:.2f}' for x in c) or 'none'
            print(f'POLY {poly:8s} {kind:5s} rho={rho}: as built {f(cross(a))} | streamed prefetch {f(cross(b))}; gain at R/M max {max(a)[1]:+.1f} / {max(b)[1]:+.1f}')
