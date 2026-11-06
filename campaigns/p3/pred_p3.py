# P3 predictions with the FROZEN model (tierzk_model2.py md5 84e73be3, calib.json md5 422ae296), computed before the P3 runs.
# (a) cb_on: static vs TierZK (tile boundary) vs TierZK admitting only at component boundaries; n=2^26, S=2, tile 2^24, D=2,
#     lambda = 0.15/0.21/0.28, 50 arrivals, 20 seeds. (b) c26: page-cache reads at 2^26, read time per tile scaled by 77/122 (the
#     ratio measured at 2^24 in P2): an ESTIMATE, the read time at 2^26 through the page cache was not measured before P3.
import sys, json, statistics as st, hashlib, os
D0 = sys.argv[1]; sys.path.insert(0, D0); import tierzk_model2 as M
for f, w in (('tierzk_model2.py', '84e73be3'), ('calib.json', '422ae296')):
    assert hashlib.md5(open(os.path.join(D0, f), 'rb').read()).hexdigest()[:8] == w
cal = json.load(open(os.path.join(D0, 'calib.json')))
# --- copied verbatim from posthoc_model.py (P2 post hoc analysis) ---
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

# --- end of copy ---
SEEDS = [101, 103, 107, 109, 113, 127, 131, 137, 139, 149, 151, 157, 163, 167, 173, 179, 181, 191, 193, 197]
print('# P3 PREDICTIONS (frozen model 84e73be3 / calib 422ae296), fixed before the P3 runs')
print('## (a) cb_on: mean-latency reduction vs static batching, median (range) over 20 seeds')
for lam in (0.15, 0.21, 0.28):
    t, c = [], []
    for sd in SEEDS:
        a = M.online(cal, 26, 24, 2, 2, 'static', lam, 50, sd); b = M.online(cal, 26, 24, 2, 2, 'carousel', lam, 50, sd)
        k = ring_component_boundary(cal, 26, 24, 2, 2, lam, 50, sd); t.append(100 * (1 - b / a)); c.append(100 * (1 - k / a))
    print(f'  lambda={lam}: tile boundary {st.median(t):.1f}% ({min(t):.1f}..{max(t):.1f}); component boundary {st.median(c):.1f}% ({min(c):.1f}..{max(c):.1f}); tile better than component in {sum(x > y for x, y in zip(t, c))}/20 seeds')
print('## (b) c26 estimate: page-cache reads at 2^26 (read per tile x 77/122)')
c2 = scaled(cal, fr=77 / 122); pp = M.offline(c2, 26, 24, 2, 2); cap = 1000 / pp
G = M.ring(26, 24, 5); print(f'  offline per proof {pp:.0f} ms, capacity {cap:.3f}/s, R/M {len(G) * c2["read_ms"]["24"] / sum(M.g_call(c2, j, 24) for j in G):.2f}')
for rho in (0.45, 0.65, 0.85):
    lam = rho * cap; r = []
    for sd in SEEDS[:5]:
        a = M.online(c2, 26, 24, 2, 2, 'static', lam, 50, sd); b = M.online(c2, 26, 24, 2, 2, 'carousel', lam, 50, sd); r.append(100 * (1 - b / a))
    print(f'  rho={rho}: lambda={lam:.3f}/s reduction {st.median(r):.1f}% ({min(r):.1f}..{max(r):.1f})')
