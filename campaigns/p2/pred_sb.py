import sys, json, statistics as st, hashlib, os
D0 = sys.argv[1]; sys.path.insert(0, D0)
import tierzk_model2 as M
for f, want in (('tierzk_model2.py', '84e73be3'), ('calib.json', '422ae296')):
    assert hashlib.md5(open(os.path.join(D0, f), 'rb').read()).hexdigest()[:8] == want, f
cal = json.load(open(os.path.join(D0, 'calib.json')))
print("# PREDICTION before the sb runs (frozen model 84e73be3 / calib 422ae296); n=2^26, tiles 2^24, D=2, 100 arrivals, seeds 101/103/107")
for S in (4, 8):
    pp = M.offline(cal, 26, 24, 2, S); cap = 1000.0 / pp
    print(f"S={S}: offline per-proof {pp:.0f} ms, capacity {cap:.3f} proofs/s")
    for rho in (0.45, 0.65, 0.85):
        lam = rho * cap; R = []
        for sd in (101, 103, 107):
            a = M.online(cal, 26, 24, 2, S, 'static', lam, 100, sd); b = M.online(cal, 26, 24, 2, S, 'carousel', lam, 100, sd)
            R.append(100 * (a - b) / a)
        print(f"  rho={rho}: lambda={lam:.3f}/s  reduction median {st.median(R):.1f}% (range {min(R):.1f}..{max(R):.1f})")
