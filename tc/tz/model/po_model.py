"""TierZK-PO in the frozen model (E12b, PLAN.md 2e): the carousel of tierzk_model_rv.online_rv, except that the POLY of an admitted
proof runs on a second stream. One worker runs one POLY at a time, from the later of its take and the end of the previous POLY;
the proof joins the scan at the first tile boundary after its POLY ends. While no proof is in flight the ring waits for the
next POLY end or arrival. alpha: slowdown of a tile's MSM while a POLY runs (0 = POLY hidden for free: the bound of the paper's
mechanism claim). Same arrivals, tile costs and calibration as online_rv."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tierzk_model2 as M, tierzk_model_rv as R  # noqa


def online_po(cal, cal_res, lgN, lgT, D, S, lam, n, seed, K, alpha=0.0):
    _, rv, gv = R.tile_costs(cal, cal_res, lgN, lgT, K)
    G = len(rv); P = cal['poly_ms']; arr = M.arrivals(lam, n, seed)
    t = 0.0; i = 0; fl = []; pend = []; free = S; g = 0; rd_t = 0.0; ce_hist = {}; wfree = 0.0; lat = []; ev = []
    while i < n or fl or pend:
        while i < n and arr[i] <= t and free > 0:              # take at a tile boundary, POLY to the worker
            st = max(t, wfree); wfree = st + P; pend.append([wfree, arr[i], t, st]); free -= 1; i += 1
        for p in [p for p in pend if p[0] <= t]:               # POLY ended: join here
            fl.append([p[1], G, p[2]]); pend.remove(p)
        if not fl:                                             # the ring waits for a POLY end or the next arrival
            nxt = [p[0] for p in pend] + ([arr[i]] if i < n and free > 0 else [])
            t = max(t, min(nxt)); continue
        rd_t = max(rd_t, ce_hist.get(g - D, 0.0)) + rv[g % G]
        cs = max(rd_t, t)
        busy = any(p[3] < cs + len(fl) * gv[g % G] and p[0] > cs for p in pend)
        ce = cs + len(fl) * gv[g % G] * (1 + (alpha if busy else 0.0)); ce_hist[g] = ce; t = ce
        for p in fl: p[1] -= 1
        done = [p for p in fl if p[1] == 0]; fl = [p for p in fl if p[1] > 0]
        for p in done:
            lat.append(t - p[0]); ev.append((p[0], p[2], t))
        free += len(done); g += 1
    return sum(lat) / len(lat) / 1000.0, ev
