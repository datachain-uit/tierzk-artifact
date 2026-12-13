"""Checks the TierZK-PO events of one v13p7 process (E12b): every proof of the po configuration has one event line with
take <= admit <= done, and counts the proofs whose POLY (take to admit) overlapped the scan of another proof in flight
(admit to done of that proof). The count shows that POLY ran beside the scan; it is reported, and the smoke test requires it
to be positive at a load where proofs overlap.
    python3 -I tz/run/pocheck.py <process output> [narr]"""
import sys
f = sys.argv[1]; n = int(sys.argv[2]) if len(sys.argv) > 2 else 50
ev = []
for l in open(f, errors='replace'):
    if l.startswith('# ev,') and ':po,' in l:
        d = dict(x.split('=', 1) for x in l.strip()[5:].split(',') if '=' in x)
        ev.append((int(d['proof']), float(d['take_ms']), float(d['admit_ms']), float(d['done_ms'])))
order = all(tk <= ad + 0.05 and ad <= dn + 0.05 for _, tk, ad, dn in ev)
ov = sum(any(o != p and ad2 < ad and dn2 > tk for o, _, ad2, dn2 in ev) for p, tk, ad, dn in ev)
ok = len(ev) == n and len({p for p, *_ in ev}) == n and order
print(f'po_events={len(ev)} po_order={int(order)} po_overlap={ov} po_ok={int(ok)}')
