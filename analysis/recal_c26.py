# Post hoc (analysis_plan_p3, stage c26): frozen model (tierzk_model2.py unchanged) recalibrated from the c26_off traces.
import sys, glob, statistics as st, collections
sys.path.insert(0, '.'); import tierzk_model2 as M
cal = M.calibrate(['../runs_p3/g16_p3_c26_off_x_171.out'])
G = M.ring(26, 24, 5); r = cal['read_ms']['24']; c = sum(M.g_call(cal, j, 24) for j in G)
print(f'read/tile {r:.1f} ms; reads per pass {len(G)*r:.0f} ms; MSM per proof {c:.0f} ms; R/M {len(G)*r/c:.2f}; poly {cal["poly_ms"]:.1f}')
for B in (1, 2): print(f'offline B={B}: model {M.offline(cal, 26, 24, 2, B):.0f} ms/proof')
D = collections.defaultdict(dict)
for f in glob.glob('../runs_p3/g16_p3_c26_on_*.out'):
    for l in open(f):
        if l.startswith('tierzk_online'):
            d = dict(x.split('=', 1) for x in l.strip().split(',')[1:] if '=' in x)
            D[(float(d['lambda']), int(d['seed']))]['st' if 'greedy' in d['cfg'] else 'tz'] = float(d['mean_s'])
for lam in sorted({k[0] for k in D}):
    pr = []
    for sd in (101, 103, 107, 109, 113):
        a = M.online(cal, 26, 24, 2, 2, 'static', lam, 50, sd); b = M.online(cal, 26, 24, 2, 2, 'carousel', lam, 50, sd); pr.append(100 * (1 - b / a))
    ms = [100 * (1 - D[(lam, sd)]['tz'] / D[(lam, sd)]['st']) for sd in (101, 103, 107, 109, 113)]
    print(f'lambda={lam}: model {st.median(pr):.1f}% ({min(pr):.1f}..{max(pr):.1f}); measured {st.median(ms):.1f}% ({min(ms):.1f}..{max(ms):.1f})')
