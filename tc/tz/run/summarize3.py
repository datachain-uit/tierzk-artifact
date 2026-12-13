"""Summary line of one E12b online process: mean and p90 latency of st2 (static batching, streamed prefetch), TierZK and
TierZK-PO, the paired reductions (PO vs TierZK, PO vs st2, TierZK vs st2), and cell_ok (exit 0, three policies, every proof
equal to the reference, reference checks passed)."""
import sys
f, extra = sys.argv[1], sys.argv[2:]
lines = [l.strip() for l in open(f, errors='replace')]
on = {}
for l in lines:
    if l.startswith('tierzk_online,'):
        d = dict(x.split('=', 1) for x in l.split(',')[1:] if '=' in x)
        c = d['cfg']
        on['static' if c.startswith('online-greedy') else 'po' if c.split(':')[-1] == 'po' else 'tierzk'] = d
kv = dict(x.split('=', 1) for x in extra)
ok = (kv.get('exit') == '0' and len(on) == 3 and all(d.get('msm_mismatch') == '0' for d in on.values())
      and any('checks_failed=0' in l for l in lines))
out = list(extra)
if len(on) == 3:
    s, t, p = (float(on[k]['mean_s']) for k in ('static', 'tierzk', 'po'))
    out += [f'static_mean_s={s}', f'tierzk_mean_s={t}', f'po_mean_s={p}'] + [f"{k}_p90_s={on[k]['p90_s']}" for k in ('static', 'tierzk', 'po')]
    out += [f'red_po_tz_pct={100 * (1 - p / t):.3f}', f'red_po_st2_pct={100 * (1 - p / s):.3f}', f'red_tz_st2_pct={100 * (1 - t / s):.3f}']
print('cell ' + ' '.join(out) + f' cell_ok={int(ok)}')
