"""E12b wait and service split (ANALYSIS OF SCORED DATA, no new runs).
For every E12b process and policy (st2 = static batching with streamed prefetch, TZ = TierZK inline,
PO = TierZK with the polynomial phase on a second stream), from the per-proof event lines
'# ev,cfg=...,arr_ms,admit_ms,done_ms,take_ms':
  Wq = take - arr   (queue: until the policy takes the proof into a slot or a pass)
  P  = admit - take (until the proof joins the scan; TierZK: its polynomial phase; static: 0)
  S  = done - admit (in service; static: includes the polynomial phase and the prefetch)
  L  = done - arr   (latency; its mean is checked against the logged mean_s)
Per cell (k, rho): median over the five seeds of the per-process means, in ms.
    python3 -I tz/analysis/wt_e12b.py results/uitgpu/E12b/logs > results/model/wt_e12b.txt"""
import os, re, sys, statistics as st
D = sys.argv[1] if len(sys.argv) > 1 else 'results/uitgpu/E12b/logs'
POL = {'online-greedy:24:2:b2:hf:w': 'st2', 'online-carousel:24:2:b2:hf': 'TZ', 'online-carousel:24:2:b2:hf:po': 'PO'}
EV = re.compile(r'^# ev,cfg=([^,]+),proof=(\d+),slot=\d+,arr_ms=([\d.]+),admit_ms=([\d.]+),join_tile=\d+,done_ms=([\d.]+),take_ms=([\d.]+)')
MS = re.compile(r'^tierzk_online,.*cfg=([^,]+),.*mean_s=([\d.]+)')
FN = re.compile(r'_on_even_k(\d+)_r([\d.]+)_s(\d+)_po_r0\.out$')
cells, maxdiff, nproc = {}, 0.0, 0
for f in sorted(os.listdir(D)):
    m = FN.search(f)
    if not m or 'pilot' in f: continue
    k, rho, seed = int(m.group(1)), m.group(2), int(m.group(3))
    ev = {p: [] for p in POL.values()}; logged = {}
    for line in open(os.path.join(D, f)):
        e = EV.match(line)
        if e and e.group(1) in POL:
            a, ad, dn, tk = float(e.group(3)), float(e.group(4)), float(e.group(5)), float(e.group(6))
            ev[POL[e.group(1)]].append((tk - a, ad - tk, dn - ad, dn - a))
        s = MS.match(line)
        if s and s.group(1) in POL: logged[POL[s.group(1)]] = float(s.group(2))
    if any(len(v) != 50 for v in ev.values()): print('# skip', f, {p: len(v) for p, v in ev.items()}); continue
    nproc += 1
    for p, v in ev.items():
        means = [sum(x[i] for x in v) / 50 for i in range(4)]
        maxdiff = max(maxdiff, abs(means[3] / 1000 - logged[p]))
        cells.setdefault((k, rho), {}).setdefault(p, []).append(means)
print(f'# processes {nproc}; max |mean L - logged mean_s| = {maxdiff:.4f} s')
print('# per cell: median over seeds of per-process means, ms. Wq queue, P to join, S service, L latency')
print('# k  rho  | st2 Wq S L | TZ Wq P S L | PO Wq P S L | PO-TZ: dWq dP dS dL | TZ-st2: dW(=Wq+P) dS dL | PO-st2: dW(=Wq+P) dS dL')
med = lambda xs: st.median(xs)
for (k, rho) in sorted(cells, key=lambda c: (c[0], c[1])):
    c = cells[(k, rho)]
    g = {p: [med([m[i] for m in c[p]]) for i in range(4)] for p in c}
    d = lambda p, q, i: med([a[i] - b[i] for a, b in zip(c[p], c[q])])
    dw = med([(a[0] + a[1]) - (b[0] + b[1]) for a, b in zip(c['TZ'], c['st2'])])
    dwo = med([(a[0] + a[1]) - (b[0] + b[1]) for a, b in zip(c['PO'], c['st2'])])
    s, t, o = g['st2'], g['TZ'], g['PO']
    print(f'k={k:2d} {rho} | st2 {s[0]:5.0f} {s[2]:5.0f} {s[3]:5.0f} | TZ {t[0]:5.0f} {t[1]:4.0f} {t[2]:5.0f} {t[3]:5.0f} | '
          f'PO {o[0]:5.0f} {o[1]:4.0f} {o[2]:5.0f} {o[3]:5.0f} | PO-TZ {d("PO","TZ",0):+5.0f} {d("PO","TZ",1):+4.0f} {d("PO","TZ",2):+5.0f} {d("PO","TZ",3):+5.0f} | '
          f'TZ-st2 {dw:+5.0f} {d("TZ","st2",2):+5.0f} {d("TZ","st2",3):+5.0f} | PO-st2 {dwo:+5.0f} {d("PO","st2",2):+5.0f} {d("PO","st2",3):+5.0f}')
