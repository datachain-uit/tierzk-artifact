"""TierZK model v2 with per-tile read and MSM times (tierzk_tc, experiments E7 to E9).

The frozen model tierzk_model2.py (md5 84e73be3) and its calibration calib.json (md5 422ae296) are imported unchanged.
New here: a set K of ring positions whose tiles are held in device memory (binary v13p4, TZ_KEYVRAM_TILES). A resident
tile has no read time, and its per-call MSM time comes from a second calibration that the frozen calibrate() makes from
the key-in-device-memory traces of P2 (kv_off, job 161). offline_rv and online_rv follow tierzk_model2.offline and
tierzk_model2.online step by step, with the read time r and the MSM time g taken per tile; with an empty K they reproduce
tierzk_model2 (test_model_rv.py). online_rv also returns, per proof, the arrival, the time it leaves the queue (take: batch
start for static batching, start of POLY for the carousel, as the v13p4 event lines) and the completion time.
"""
import hashlib, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import tierzk_model2 as M  # noqa: E402

FROZEN = {'tierzk_model2.py': '84e73be3', 'calib.json': '422ae296'}


def md5(path):
    return hashlib.md5(open(path, 'rb').read()).hexdigest()


def check_frozen(d=HERE):
    for f, want in FROZEN.items():
        h = md5(os.path.join(d, f))[:8]
        assert h == want, f'{f}: md5 {h}, expected {want}'


def resident(G, k):
    """Ring positions held in device memory, evenly spaced (same rule as v13p4)."""
    return {g for g in range(G) if ((g + 1) * k) // G > (g * k) // G}


def tile_costs(cal, cal_res, lgN, lgT, K, NC=5):
    seq = M.ring(lgN, lgT, NC)
    r = cal['read_ms'][str(lgT)]
    rv = [0.0 if g in K else r for g in range(len(seq))]
    gv = [M.g_call(cal_res if g in K else cal, j, lgT) for g, j in enumerate(seq)]
    return seq, rv, gv


def r_over_m(cal, cal_res, lgN, lgT, K):
    _, rv, gv = tile_costs(cal, cal_res, lgN, lgT, K)
    return sum(rv) / sum(gv), sum(rv), sum(gv)


def offline_rv(cal, cal_res, lgN, lgT, D, B, K):
    _, rv, gv = tile_costs(cal, cal_res, lgN, lgT, K)
    t = B * cal['poly_ms']; G = len(rv)
    rs = [0.0] * G; re_ = [0.0] * G; cs = [0.0] * G; ce = [0.0] * G
    for g in range(G):
        rs[g] = max(re_[g - 1] if g else t, ce[g - D] if g >= D else t); re_[g] = rs[g] + rv[g]
        cs[g] = max(re_[g], ce[g - 1] if g else t); ce[g] = cs[g] + B * gv[g]
    return ce[-1] / B   # ms per proof


def online_rv(cal, cal_res, lgN, lgT, D, S, policy, lam, n, seed, K):
    """Mean latency (s) and per-proof (arrival, take, done) in ms for 'carousel' or 'static' (warm)."""
    _, rv, gv = tile_costs(cal, cal_res, lgN, lgT, K)
    G = len(rv); P = cal['poly_ms']
    arr = M.arrivals(lam, n, seed); lat = []; ev = []
    if policy == 'static':
        t = 0.0; i = 0; pf0 = 0.0
        while i < n:
            t = max(t, arr[i]); k = 0
            while i + k < n and arr[i + k] <= t and k < S: k += 1
            pre = min(D, G)
            take = t
            t0 = max(t + k * P, pf0 + sum(rv[:pre]))
            re_ = [0.0] * G; ce = [0.0] * G
            for g in range(G):
                if g < pre: re_[g] = pf0 + sum(rv[:g + 1])
                else: re_[g] = max(re_[g - 1] if g > pre else t0, ce[g - D]) + rv[g]
                cs = max(re_[g], ce[g - 1] if g else t0); ce[g] = cs + k * gv[g]
            t = ce[-1]; pf0 = t
            for b in range(k):
                lat.append(t - arr[i + b]); ev.append((arr[i + b], take, t))
            i += k
    else:
        t = 0.0; i = 0; fl = []; free = S; g = 0; rd_t = 0.0; ce_hist = {}
        while i < n or fl:
            if not fl and i < n and arr[i] > t: t = arr[i]
            while i < n and arr[i] <= t and free > 0:
                take = t; t += P; fl.append([arr[i], G, take]); free -= 1; i += 1
            rd_t = max(rd_t, ce_hist.get(g - D, 0.0)) + rv[g % G]
            cs = max(rd_t, t); ce = cs + len(fl) * gv[g % G]; ce_hist[g] = ce; t = ce
            for p in fl: p[1] -= 1
            done = [p for p in fl if p[1] == 0]; fl = [p for p in fl if p[1] > 0]
            for p in done:
                lat.append(t - p[0]); ev.append((p[0], p[2], t))
            free += len(done); g += 1
    return sum(lat) / len(lat) / 1000.0, ev


def decompose(ev):
    """Mean wait (take - arrival), mean service (done - take), in ms, and per-proof (service, co-runners) pairs:
    co-runners c_i = time average of (proofs in service - 1) over the proof's own service interval."""
    W = [tk - a for a, tk, d in ev]; T = [d - tk for a, tk, d in ev]
    iv = [(tk, d) for a, tk, d in ev]; pairs = []
    for (s0, d0), Ti in zip(iv, T):
        if Ti <= 0: continue
        ov = sum(max(0.0, min(d0, d1) - max(s0, s1)) for (s1, d1) in iv) - Ti
        pairs.append((Ti, ov / Ti))
    return sum(W) / len(W), sum(T) / len(T), pairs


def ols_slope(pairs):
    xs = [c for _, c in pairs]; ys = [t for t, _ in pairs]; n = len(xs)
    if n < 3: return float('nan')
    mx = sum(xs) / n; my = sum(ys) / n; sxx = sum((x - mx) ** 2 for x in xs)
    return float('nan') if sxx <= 0 else sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sxx
