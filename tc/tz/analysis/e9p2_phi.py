"""E9 part 2 add-on (MODEL ANALYSIS): does the offline sharing ratio phi = t(B=2)/t(B=1) collapse placement and page cache
onto one curve, against the as-built static batching and against static batching with streamed-tile prefetch?
    python3 -I tz/analysis/e9p2_phi.py results/uitgpu/E7/pred_rm_recal_full.json results/model/E9p2/phi_model"""
import json, os, sys, statistics as st
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'model'))
import tierzk_model_rv as R  # noqa
import e9p2_static_prefetch as SP  # noqa  (prints its table on import)
J = json.load(open(sys.argv[1])); CS, CR = SP.CS, SP.CR; CPC = J['cfg']['pc_k0']['cal_stream']; G, D, S, N = 24, 2, 2, 50

def Kf(kind, k): return R.resident(G, k) if kind == 'even' else set(range(k)) if kind == 'block' else set(range(G - k, G))

def quad_resid(xs, ys):
    n = len(xs); X = [[1, x, x * x] for x in xs]
    A = [[sum(X[i][a] * X[i][b] for i in range(n)) for b in range(3)] + [sum(X[i][a] * ys[i] for i in range(n))] for a in range(3)]
    for c in range(3):
        p = max(range(c, 3), key=lambda r: abs(A[r][c])); A[c], A[p] = A[p], A[c]
        for r in range(3):
            if r != c: f = A[r][c] / A[c][c]; A[r] = [a - f * b for a, b in zip(A[r], A[c])]
    co = [A[r][3] / A[r][r] for r in range(3)]
    return (sum((y - co[0] - co[1] * x - co[2] * x * x) ** 2 for x, y in zip(xs, ys)) / n) ** .5

rows = []
for rho in (0.45, 0.65, 0.85):
    for kind in ('even', 'block', 'blast', 'pc'):
        for k in ([0] if kind == 'pc' else range(0, 25, 2)):
            cs, cr = (CPC, CPC) if kind == 'pc' else (CS, CR); KK = set() if kind == 'pc' else Kf(kind, k)
            b1 = R.offline_rv(cs, cr, 26, 24, D, 1, KK); b2 = R.offline_rv(cs, cr, 26, 24, D, 2, KK); lam = round(rho * 1000 / b2, 3)
            g0 = []; g1 = []
            for sd in SP.SEEDS:
                s0, _ = R.online_rv(cs, cr, 26, 24, D, S, 'static', lam, N, sd, KK); tz, _ = R.online_rv(cs, cr, 26, 24, D, S, 'carousel', lam, N, sd, KK)
                s1 = SP.static_streamed_prefetch(cs, cr, KK, lam, sd); g0.append(100 * (1 - tz / s0)); g1.append(100 * (1 - tz / s1))
            rows.append(dict(rho=rho, phi=b2 / b1, kind=kind, k=k, rm=R.r_over_m(cs, cr, 26, 24, KK)[0], red_asbuilt=st.median(g0), red_fair=st.median(g1)))
out = ['# phi collapse (MODEL): residual sd (points) of a quadratic fit of the reduction on R/M and on phi, all arms pooled']
for rho in (0.45, 0.65, 0.85):
    Rr = [r for r in rows if r['rho'] == rho]
    for col in ('red_asbuilt', 'red_fair'):
        out.append(f'rho={rho} {col:11s}: vs R/M {quad_resid([r["rm"] for r in Rr], [r[col] for r in Rr]):.2f}; vs phi {quad_resid([r["phi"] for r in Rr], [r[col] for r in Rr]):.2f}')
json.dump(rows, open(sys.argv[2] + '.json', 'w'), indent=1); open(sys.argv[2] + '.txt', 'w').write('\n'.join(out) + '\n'); print('\n'.join(out))
