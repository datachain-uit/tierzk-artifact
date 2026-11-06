#!/usr/bin/env python3
"""Post-hoc analyses with the FROZEN model (tierzk_model2.py md5 84e73be3, calib.json md5 422ae296). Not part of the
predictions fixed before the campaign; every output is labelled post hoc. The frozen module is imported unchanged; the
only new code is (a) a variant of the ring policy that admits proofs only at component boundaries and (b) loops.
Usage: python3 -I posthoc_model.py <dir with tierzk_model2.py and calib.json>
"""
import sys, json, statistics as st, hashlib, os
D0 = sys.argv[1]; sys.path.insert(0, D0)
import tierzk_model2 as M
for f, want in (('tierzk_model2.py', '84e73be3'), ('calib.json', '422ae296')):
    h = hashlib.md5(open(os.path.join(D0, f), 'rb').read()).hexdigest()[:8]; assert h == want, (f, h)
cal = json.load(open(os.path.join(D0, 'calib.json')))
SEEDS = (101, 103, 107, 109, 113)

def scaled(cal, fr=1.0, fc=1.0):
    c = json.loads(json.dumps(cal))
    c['read_ms'] = {k: v * fr for k, v in c['read_ms'].items()}
    for k in list(c):
        if k not in ('read_ms', 'poly_ms', 'lgT_range') and isinstance(c[k], dict):
            c[k] = {kk: (vv * fc if isinstance(vv, (int, float)) else vv) for kk, vv in c[k].items()}
    return c

def ring_component_boundary(cal, lgN, lgT, D, S, lam, n, seed, NC=5):
    """Same as M.online(..., 'carousel') but proofs may join only at the first tile of a key component."""
    seq = M.ring(lgN, lgT, NC); G = len(seq); r = cal['read_ms'][str(lgT)]; P = cal['poly_ms']
    arr = M.arrivals(lam, n, seed); lat = []
    t = 0.0; i = 0; fl = []; free = S; g = 0; rd_t = 0.0; ce_hist = {}
    while i < n or fl:
        if not fl and i < n and arr[i] > t: t = arr[i]
        boundary = (g % G == 0) or (seq[g % G] != seq[(g - 1) % G])
        while boundary and i < n and arr[i] <= t and free > 0: t += P; fl.append([arr[i], G]); free -= 1; i += 1
        rd_t = max(rd_t, ce_hist.get(g - D, 0.0)) + r
        cs = max(rd_t, t); ce = cs + len(fl) * M.g_call(cal, seq[g % G], lgT); ce_hist[g] = ce; t = ce
        for p in fl: p[1] -= 1
        done = [p for p in fl if p[1] == 0]; fl = [p for p in fl if p[1] > 0]
        lat += [t - p[0] for p in done]; free += len(done); g += 1
    return st.mean(lat) / 1000.0

def red(c, S, rho, n=50, lgT=24, D=2, policy_b='carousel'):
    cap = 1000.0 / M.offline(c, 26, lgT, D, S); lam = rho * cap; R = []
    for sd in SEEDS:
        a = M.online(c, 26, lgT, D, S, 'static', lam, n, sd)
        b = M.online(c, 26, lgT, D, S, 'carousel', lam, n, sd) if policy_b == 'carousel' else ring_component_boundary(c, 26, lgT, D, S, lam, n, sd)
        R.append(100 * (1 - b / a))
    return lam, st.median(R), min(R), max(R)

print('# POST HOC. Frozen model; synthetic workload; S=2, tiles 2^24, D=2 unless stated.')
print('## 1. Out-of-sample offline prediction at n=2^25 (calibration was n=2^26 only); compare with Table 3 (synthetic):')
for lab, args, meas in (('TierZK B=2 tile 2^24 D=2', (25, 24, 2, 2), 1606.0), ('single-proof B=1 tile 2^24 D=2', (25, 24, 2, 1), 2985.0),
                        ('bellperson-style B=2 tile 2^25 D=2', (25, 25, 2, 2), 1633.0)):
    p = M.offline(cal, *args); print(f'  {lab}: predicted {p:.0f} ms, measured {meas:.0f} ms, error {(p - meas) / meas * 100:+.1f}%')
print('## 2. Reduction of mean latency vs storage speed (read time scaled; load = same rho of the scaled capacity), 50 arrivals:')
for fr in (0.25, 0.5, 1.0, 2.0):
    c = scaled(cal, fr=fr)
    for rho in (0.45, 0.65, 0.85):
        lam, m, lo, hi = red(c, 2, rho); print(f'  read x{fr:<4} rho={rho}: lambda={lam:.3f}/s  median {m:.1f}% ({lo:.1f}..{hi:.1f})')
print('## 3. Reduction vs number of proof slots S (hypothetical device memory), rho=0.65, read x1:')
for S in (2, 3, 4):
    lam, m, lo, hi = red(cal, S, 0.65); print(f'  S={S}: lambda={lam:.3f}/s  median {m:.1f}% ({lo:.1f}..{hi:.1f})')
print('## 4. Tile-boundary vs component-boundary admission (both vs static batch), S=2:')
for rho in (0.45, 0.65, 0.85):
    _, mt, lt, ht = red(cal, 2, rho); _, mc, lc, hc = red(cal, 2, rho, policy_b='component')
    print(f'  rho={rho}: tile boundary {mt:.1f}% ({lt:.1f}..{ht:.1f}); component boundary {mc:.1f}% ({lc:.1f}..{hc:.1f})')
print('## 5. Run length: 50 vs 500 arrivals (model), S=2:')
for rho in (0.25, 0.45, 0.65, 0.85):
    l5 = red(cal, 2, rho, n=50); l50 = red(cal, 2, rho, n=500)
    print(f'  rho={rho}: 50 arrivals {l5[1]:.1f}%  500 arrivals {l50[1]:.1f}% ({l50[2]:.1f}..{l50[3]:.1f})')
