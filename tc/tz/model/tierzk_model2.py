"""TierZK model v2 (for the final campaign).

Ring with NC key components in a fixed cyclic order; component 4 (B in G2) has tiles of tn/2 points (same bytes as a G1 tile).
Per-tile read time r(lgT) and per-call MSM time g_j(lgT) = a_j + b_j * 2^lgT are calibrated ONLY from '# trace' lines
(TZ_TRACE=1, B proofs per tile) of the calibration runs; valid only inside the calibrated tile range (no extrapolation).

  python3 tierzk_model2.py calibrate <run .out files ...>   -> writes calib.json
  python3 tierzk_model2.py predict calib.json               -> offline/online predictions for the final campaign grid
"""
import json, math, re, sys, glob, random, statistics as st, itertools

POLY_MS = None   # per proof, from the calibration runs ('poly_med_ms' of stream configs / B)

def parse(files):
    """'# trace lgT= B= g= key= rs= re= cs= ce=' lines -> {(lgT,B): [pass, ...]}, pass = {g: (key, rs, re, cs, ce)}.
    A new pass starts at g=0; ALL passes (warm-up and timed repetitions) are kept and medians are taken over them."""
    runs = {}
    for f in files:
        cur = None
        for l in open(f, errors='replace'):
            m = re.match(r'# trace lgT=(\d+) B=(\d+) g=(\d+) key=(\d+) rs=([\d.]+) re=([\d.]+) cs=([\d.]+) ce=([\d.]+)', l)
            if not m: continue
            lgT, B, g, k = map(int, m.groups()[:4]); rs, re_, cs, ce = map(float, m.groups()[4:])
            if g == 0: cur = {}; runs.setdefault((lgT, B), []).append(cur)
            cur[g] = (k, rs, re_, cs, ce)
    return runs

def calibrate(files):
    runs = parse(files); per_call = {}; reads = {}
    for (lgT, B), passes in runs.items():
        for d in passes:
            for g, (k, rs, re_, cs, ce) in d.items():
                per_call.setdefault((k, lgT), []).append((ce - cs) / B)
                reads.setdefault(lgT, []).append(re_ - rs)
    lgTs = sorted({l for _, l in per_call})
    cal = {'lgT_range': [min(lgTs), max(lgTs)], 'read_ms': {}, 'g': {}}
    for l in lgTs: cal['read_ms'][str(l)] = st.median(reads[l])
    for k in sorted({k for k, _ in per_call}):
        xs = [2 ** l for l in lgTs if (k, l) in per_call]; ys = [st.median(per_call[(k, l)]) for l in lgTs if (k, l) in per_call]
        n = len(xs); mx, my = sum(xs) / n, sum(ys) / n
        b = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / max(1e-12, sum((x - mx) ** 2 for x in xs)); a = my - b * mx
        cal['g'][str(k)] = {'a': a, 'b': b, 'points': {str(l): st.median(per_call[(k, l)]) for l in lgTs if (k, l) in per_call}}
    polys = []
    for f in files:
        for l in open(f, errors='replace'):
            m = re.search(r'cfg=stream:\d+:\d+:b(\d+)[^,]*,.*poly_med_ms=([\d.]+)', l)
            if m: polys.append(float(m.group(2)) / int(m.group(1)))
    cal['poly_ms'] = st.median(polys) if polys else None
    return cal

def ring(lgN, lgT, NC, hf=True):
    O4 = {True: [3, 0, 1, 2], False: [0, 1, 2, 3]}; O5 = {True: [3, 0, 1, 2, 4], False: [0, 1, 2, 4, 3]}
    seq = []
    for j in (O5 if NC == 5 else O4)[hf]:
        T = 2 ** (lgN - lgT) * (2 if j == 4 else 1); seq += [j] * T
    return seq

def g_call(cal, j, lgT):
    lo, hi = cal['lgT_range']; assert lo <= lgT <= hi, f'lgT={lgT} outside calibrated range {lo}..{hi}'
    c = cal['g'][str(j)]; return c['points'][str(lgT)]   # measured median per call at the calibrated tile sizes (no fit needed:
                                                          # predictions are only made at these sizes; a+b*2^lgT kept for reference)

def offline(cal, lgN, lgT, D, B, NC=5):
    seq = ring(lgN, lgT, NC); r = cal['read_ms'][str(lgT)]; t = B * cal['poly_ms']; G = len(seq)
    rs = [0.0] * G; re_ = [0.0] * G; cs = [0.0] * G; ce = [0.0] * G
    for g in range(G):
        rs[g] = max(re_[g - 1] if g else t, ce[g - D] if g >= D else t); re_[g] = rs[g] + r
        cs[g] = max(re_[g], ce[g - 1] if g else t); ce[g] = cs[g] + B * g_call(cal, seq[g], lgT)
    return ce[-1] / B   # ms per proof

def arrivals(lam, n, seed, norm=True):   # same generator as tierzk_groth16 v13 (splitmix64), incl. TZ_NORM rescaling
    M = (1 << 64) - 1; st_ = seed; t = 0.0; out = []
    for _ in range(n):
        st_ = (st_ + 0x9e3779b97f4a7c15) & M; z = st_
        z = ((z ^ (z >> 30)) * 0xbf58476d1ce4e5b9) & M; z = ((z ^ (z >> 27)) * 0x94d049bb133111eb) & M; z ^= z >> 31
        u = (z >> 11) * (1.0 / 9007199254740992.0); t += -math.log(1.0 - u) / lam * 1000.0; out.append(t)
    if norm: sc = (n / lam * 1000.0) / out[-1]; out = [x * sc for x in out]
    return out

def online(cal, lgN, lgT, D, S, policy, lam, n, seed, NC=5):
    """Mean latency (s) of 'carousel' or 'static' (warm: first D tiles prefetched) with the same tile size, D and S."""
    seq = ring(lgN, lgT, NC); G = len(seq); r = cal['read_ms'][str(lgT)]; P = cal['poly_ms']
    arr = arrivals(lam, n, seed); lat = []
    if policy == 'static':
        # warm static batch as implemented: after each pass (and at start) a prefetch thread reads the first D tiles of the
        # next pass one after another; the next pass waits for them, then reads the rest with D buffers.
        t = 0.0; i = 0; pf0 = 0.0
        while i < n:
            t = max(t, arr[i]); k = 0
            while i + k < n and arr[i + k] <= t and k < S: k += 1
            pre = min(D, G)
            t0 = max(t + k * P, pf0 + pre * r)   # POLY of the batch (sequential), then pf.join(): the pass starts only when
                                                 # both POLY and the prefetch of the first D tiles are done (v13 run_online)
            re_ = [0.0] * G; ce = [0.0] * G
            for g in range(G):
                if g < pre: re_[g] = pf0 + (g + 1) * r                                 # prefetched since pf0
                else: re_[g] = max(re_[g - 1] if g > pre else t0, ce[g - D]) + r      # reader thread starts with the pass
                cs = max(re_[g], ce[g - 1] if g else t0); ce[g] = cs + k * g_call(cal, seq[g], lgT)
            t = ce[-1]; pf0 = t; lat += [t - arr[i + b] for b in range(k)]; i += k
    else:
        t = 0.0; i = 0; fl = []; free = S; g = 0; re_hist = {}; ce_prev = 0.0; rd_t = 0.0; ce_hist = {}
        while i < n or fl:
            if not fl and i < n and arr[i] > t: t = arr[i]
            while i < n and arr[i] <= t and free > 0: t += P; fl.append([arr[i], G]); free -= 1; i += 1
            # reader: tile g ready at max(previous read end, release of buffer g-D) + r (reader runs continuously)
            rd_t = max(rd_t, ce_hist.get(g - D, 0.0)) + r if g >= 0 else 0.0
            cs = max(rd_t, t); ce = cs + len(fl) * g_call(cal, seq[g % G], lgT); ce_hist[g] = ce; t = ce
            for p in fl: p[1] -= 1
            done = [p for p in fl if p[1] == 0]; fl = [p for p in fl if p[1] > 0]
            lat += [t - p[0] for p in done]; free += len(done); g += 1
    return st.mean(lat) / 1000.0

if __name__ == '__main__':
    if sys.argv[1] == 'calibrate':
        cal = calibrate([f for a in sys.argv[2:] for f in glob.glob(a)]); json.dump(cal, open('calib.json', 'w'), indent=1); print(json.dumps(cal, indent=1))
    elif sys.argv[1] == 'predict':
        cal = json.load(open(sys.argv[2]))
        for lgT, D in itertools.product(range(cal['lgT_range'][0], cal['lgT_range'][1] + 1), (2, 3)):
            print(f'offline 2^26 lgT={lgT} D={D} B=3: {offline(cal, 26, lgT, D, 3):.1f} ms/proof')
