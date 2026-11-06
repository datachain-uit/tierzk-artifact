# Post hoc (analysis_plan stage fs): recalibrate the FROZEN model (tierzk_model2.py, unchanged) from the per-tile traces of
# fs_off_direct and fs_off_cache (n=2^24, tiles 2^23), then predict offline time per proof and online reductions.
import sys, json, statistics as st, re
sys.path.insert(0, '.'); import tierzk_model2 as M
R = '../runs_post/'
meas = {'direct': {0.544: None, 0.785: None, 1.027: None}, 'cache': {}}
def online_meas(mode):
    import glob, collections
    D = collections.defaultdict(dict)
    for f in glob.glob(R + f'g16_p2_fs_on_{mode}_*.out'):
        for l in open(f):
            if l.startswith('tierzk_online'):
                d = dict(x.split('=', 1) for x in l.strip().split(',')[1:] if '=' in x)
                D[(float(d['lambda']), int(d['seed']))]['st' if 'greedy' in d['cfg'] else 'tz'] = float(d['mean_s'])
    return D
for mode in ('direct', 'cache'):
    cal = M.calibrate([R + f'g16_p2_fs_off_{mode}_x_161.out'])
    json.dump(cal, open(f'calib_fs_{mode}.json', 'w'), indent=1)
    G = M.ring(24, 23, 5); r = cal['read_ms']['23']; c = sum(M.g_call(cal, j, 23) for j in G)
    print(f'== {mode}: read/tile {r:.1f} ms; per pass reads {len(G)*r:.0f} ms vs MSM per proof {c:.0f} ms (B=2: {2*c:.0f}); poly {cal["poly_ms"]:.1f} ms')
    for B in (1, 2): print(f'   offline B={B}: model {M.offline(cal, 24, 23, 2, B):.1f} ms/proof')
    D = online_meas(mode)
    for lam in sorted({k[0] for k in D}):
        pr, ms = [], []
        for sd in (101, 103, 107, 109, 113):
            a = M.online(cal, 24, 23, 2, 2, 'static', lam, 50, sd); b = M.online(cal, 24, 23, 2, 2, 'carousel', lam, 50, sd)
            pr.append(100 * (1 - b / a)); m = D[(lam, sd)]; ms.append(100 * (1 - m['tz'] / m['st']))
        print(f'   lambda={lam}: model reduction median {st.median(pr):.1f}% ({min(pr):.1f}..{max(pr):.1f}); measured {st.median(ms):.1f}% ({min(ms):.1f}..{max(ms):.1f})')
