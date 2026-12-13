"""E9 part 2 add-on (MODEL ANALYSIS): static batching whose warm prefetch reads the first D *streamed* tiles of the next pass
instead of the first D ring positions (which may be resident and then cost nothing). Everything else as tierzk_model_rv.online_rv.
    python3 -I tz/analysis/e9p2_static_prefetch.py   (calibration: results/uitgpu/E7/pred_rm_recal_full.json)"""
import json, os, sys, statistics as st
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'model'))
import tierzk_model2 as M, tierzk_model_rv as R  # noqa
R.check_frozen()
J = json.load(open(os.path.join(os.path.dirname(os.path.dirname(HERE)), "results", "uitgpu", "E7", "pred_rm_recal_full.json"))); CS = J['cfg']['even_k0']['cal_stream']; CR = J['cfg']['even_k24']['cal_res']
G, D, S, N = 24, 2, 2, 50; SEEDS = (101, 103, 107, 109, 113)

def static_streamed_prefetch(cs, cr, K, lam, seed):
    _, rv, gv = R.tile_costs(cs, cr, 26, 24, K); P = cs['poly_ms']; arr = M.arrivals(lam, N, seed)
    pre = [g for g in range(G) if rv[g] > 0][:D]; lat = []; t = 0.0; i = 0; pf0 = 0.0
    while i < N:
        t = max(t, arr[i]); k = 0
        while i + k < N and arr[i + k] <= t and k < S: k += 1
        ready = {}; c = pf0
        for g in pre: c += rv[g]; ready[g] = c
        t0 = max(t + k * P, max(ready.values()) if ready else 0.0)
        re_ = [0.0] * G; ce = [0.0] * G; last = t0
        for g in range(G):
            if g in ready: re_[g] = ready[g]
            else: re_[g] = max(last, ce[g - D] if g >= D else t0) + rv[g]; last = re_[g]
            cs_ = max(re_[g], ce[g - 1] if g else t0); ce[g] = cs_ + k * gv[g]
        t = ce[-1]; pf0 = t; lat += [t - arr[i + b] for b in range(k)]; i += k
    return sum(lat) / len(lat) / 1000.0

def K(kind, k): return R.resident(G, k) if kind == 'even' else set(range(k)) if kind == 'block' else set(range(G - k, G))
if __name__ == "__main__":
    print('# MODEL: reduction TierZK vs static (ring-start prefetch, as built) and vs static (streamed-tile prefetch)')
    for rho in (0.45, 0.65, 0.85):
        for k in (16, 20, 22):
            line = []
            for kind in ('even', 'block'):
                KK = K(kind, k); lam = round(rho * 1000 / R.offline_rv(CS, CR, 26, 24, D, 2, KK), 3); a = []; b = []
                for sd in SEEDS:
                    st0, _ = R.online_rv(CS, CR, 26, 24, D, S, 'static', lam, N, sd, KK)
                    tz, _ = R.online_rv(CS, CR, 26, 24, D, S, 'carousel', lam, N, sd, KK)
                    st1 = static_streamed_prefetch(CS, CR, KK, lam, sd)
                    a.append(100 * (1 - tz / st0)); b.append(100 * (1 - tz / st1))
                line.append(f'{kind} {st.median(a):+5.1f} / {st.median(b):+5.1f}')
            print(f'rho={rho} k={k}: ' + ' | '.join(line))
