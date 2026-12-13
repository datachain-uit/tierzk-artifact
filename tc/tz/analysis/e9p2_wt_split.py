"""E9 part 2 add-on (MODEL ANALYSIS): wait and service split by placement at k = 16 and 20, load 0.65 of the B = 2 capacity.
    python3 -I tz/analysis/e9p2_wt_split.py > results/model/E9p2/wt_split.txt"""
import os, sys, statistics as st
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'model'))
import tierzk_model_rv as R  # noqa
import e9p2_static_prefetch as SP  # noqa
CS, CR, G = SP.CS, SP.CR, 24
def K(kind, k): return R.resident(G, k) if kind == 'even' else set(range(k)) if kind == 'block_first' else set(range(G - k, G))
print('# MODEL: k, placement, R/M, offline B1 and B2 ms/proof, reduction, W static/TierZK, T static/TierZK (ms), wait saving, service penalty')
for k in (16, 20):
    for kind in ('even', 'block_first', 'block_last'):
        KK = K(kind, k); b1 = R.offline_rv(CS, CR, 26, 24, 2, 1, KK); b2 = R.offline_rv(CS, CR, 26, 24, 2, 2, KK); lam = round(0.65 * 1000 / b2, 3)
        W = [0, 0]; T = [0, 0]; red = []
        for sd in SP.SEEDS:
            a, ea = R.online_rv(CS, CR, 26, 24, 2, 2, 'static', lam, 50, sd, KK); b, eb = R.online_rv(CS, CR, 26, 24, 2, 2, 'carousel', lam, 50, sd, KK)
            wa, ta, _ = R.decompose(ea); wb, tb, _ = R.decompose(eb); W[0] += wa / 5; W[1] += wb / 5; T[0] += ta / 5; T[1] += tb / 5; red.append(100 * (1 - b / a))
        print(f'k={k} {kind:11s} R/M {R.r_over_m(CS, CR, 26, 24, KK)[0]:.3f} B1 {b1:.0f} B2 {b2:.0f}; red {st.median(red):+.1f}; '
              f'W {W[0]:.0f}/{W[1]:.0f} T {T[0]:.0f}/{T[1]:.0f}; wait saving {W[0] - W[1]:.0f}; service penalty {T[1] - T[0]:.0f}')
