"""Checks the arrivals of one E10 online process against tz/model/burst.py and prints arr_ok and the realized CV2.
    python3 -I tz/run/arrcheck.py <process output> <lambda> <seed> <cv2> [narr]
Both policies must see the 50 arrivals of the H2 generator (event lines, arr_ms printed to 0.1 ms), and the binary must
print its "# arrivals: h2" line once per policy when cv2 > 1."""
import os, statistics as st, sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'model'))
import burst  # noqa: E402

f, lam, seed, cv2 = sys.argv[1], float(sys.argv[2]), int(sys.argv[3]), float(sys.argv[4])
n = int(sys.argv[5]) if len(sys.argv) > 5 else 50
want = burst.h2(cv2, lam, n, seed)
ev, hdr = {}, 0
for l in open(f, errors='replace'):
    if l.startswith('# arrivals: h2'):
        hdr += 1
    if l.startswith('# ev,'):
        d = dict(x.split('=', 1) for x in l.strip()[5:].split(',') if '=' in x)
        ev.setdefault(d['cfg'], {})[int(d['proof'])] = float(d['arr_ms'])
ok = len(ev) == 2 and all(len(v) == n for v in ev.values()) and (hdr == 2 if cv2 > 1 else hdr == 0)
err = max((abs(v[i] - want[i]) for v in ev.values() for i in range(n) if i in v), default=float('inf'))
ok = ok and err <= 0.06
gaps = [b - a for a, b in zip([0.0] + want[:-1], want)]
cv2_real = st.pvariance(gaps) / st.mean(gaps) ** 2
print(f'arrivals policies={len(ev)} h2_lines={hdr} max_abs_diff_ms={err:.3f} cv2_realized={cv2_real:.2f} arr_ok={int(ok)}')
