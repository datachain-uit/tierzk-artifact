#!/usr/bin/env python3
"""Campaign P4 analysis, fixed before the runs (see analysis_plan_p4.md).
Usage: python3 analyze_p4.py <dir with p4/ and runs_p4/>
For each instance size, workload and configuration: GPU MSM time per pass (msm_gpu_med_ms, median over repetitions of one
process) of the two processes with repeated base points and the two with distinct points; ratio = median(distinct) / median(repeated).
Also the time per proof (per_proof_med_ms) at 2^24, where both files are on the same NVMe device.
Processes are used only if exit=0, every result line has fails=0, the reference has checks_failed=0, and the label has no shared=1."""
import glob, os, re, statistics as st, sys
root = sys.argv[1]; runs = os.path.join(root, 'runs_p4'); lab = os.path.join(root, 'p4', 'gate_labels.txt')
shared = {l.split()[0] for l in open(lab) if 'shared=1' in l} if os.path.exists(lab) else set()
D = {}; excl = []
for f in sorted(glob.glob(os.path.join(runs, 'g16_p4_m2*_*.out'))):
    m = re.search(r'g16_(p4_(m2[46])_(rnd|sha|pos)_(rep|dis)_(\d))_', os.path.basename(f)); name, st_, wl, kind, i = m.groups()
    meta = open(f[:-4] + '.meta').read(); txt = open(f).read()
    ok = 'exit=0' in meta and 'checks_failed=0' in txt and name not in shared
    lines = [l for l in txt.splitlines() if l.startswith('tierzk_groth16,')]
    ok = ok and lines and all('fails=0' in l for l in lines)
    if not ok: excl.append(name); continue
    for l in lines:
        kv = dict(x.split('=', 1) for x in l.split(',') if '=' in x)
        D.setdefault((st_, wl, kv['cfg'], kind), []).append((float(kv['msm_gpu_med_ms']), float(kv['per_proof_med_ms'])))
print('excluded processes:', ', '.join(excl) or 'none')
print('n     workload  cfg                    MSM ms/pass rep   dis   ratio | per-proof ms rep  dis  ratio')
worst = 0.0
for (s, wl, cfg) in sorted({k[:3] for k in D}):
    r, d = D.get((s, wl, cfg, 'rep'), []), D.get((s, wl, cfg, 'dis'), [])
    if not r or not d: print(s, wl, cfg, 'missing'); continue
    mr, md = st.median(x[0] for x in r), st.median(x[0] for x in d); q = md / mr; worst = max(worst, abs(q - 1))
    pr, pd = st.median(x[1] for x in r), st.median(x[1] for x in d)
    pp = f'{pr:8.0f} {pd:6.0f} {pd/pr:6.3f}' if s == 'm24' else '   (reads differ: HDD vs NVMe)'
    print(f'{"2^24" if s=="m24" else "2^26"}  {wl:8s}  {cfg:22s} {mr:9.1f} {md:8.1f} {q:6.3f} |{pp}   (n={len(r)}+{len(d)})')
print(f'largest |MSM ratio - 1| = {100*worst:.2f}%  -> criterion (<= 2% in every cell): {"HOLDS" if worst <= 0.02 else "FAILS"}')
