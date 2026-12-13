"""Summary line of one E7/E8 online process: both policies' mean and p90 latency, the paired reduction, and cell_ok."""
import sys
f, extra = sys.argv[1], sys.argv[2:]
lines = [l.strip() for l in open(f, errors='replace')]
on = {}
for l in lines:
    if l.startswith('tierzk_online,'):
        d = dict(x.split('=', 1) for x in l.split(',')[1:] if '=' in x)
        on['static' if d['cfg'].startswith('online-greedy') else 'tierzk'] = d
kv = dict(x.split('=', 1) for x in extra)
ok = (kv.get('exit') == '0' and len(on) == 2 and all(d.get('msm_mismatch') == '0' for d in on.values())
      and any('checks_failed=0' in l for l in lines))
out = list(extra)
if len(on) == 2:
    s, t = float(on['static']['mean_s']), float(on['tierzk']['mean_s'])
    out += [f'static_mean_s={s}', f'tierzk_mean_s={t}', f"static_p90_s={on['static']['p90_s']}", f"tierzk_p90_s={on['tierzk']['p90_s']}",
            f"static_thru={on['static']['thru_per_s']}", f"tierzk_thru={on['tierzk']['thru_per_s']}", f'reduction_pct={100 * (1 - t / s):.3f}']
print('cell ' + ' '.join(out) + f' cell_ok={int(ok)}')
