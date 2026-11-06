#!/usr/bin/env python3
"""score_cfinal.py — scores the C-final campaign against predictions_cfinal.md (P1-P8). Written and frozen BEFORE any C-final data
was seen (2026-11-01). Usage:
    python3 score_cfinal.py <dir with extracted cfinal_results_A/B (contains cfinal/ and runs/)> [--out report.md]
Every rule below is the literal rule of predictions_cfinal.md; nothing is tuned to data.
"""
import re, sys, os, glob, json, statistics as st, argparse

def kv(line):
    return dict(x.split('=', 1) for x in line.strip().split(',') if '=' in x)

def read(p):
    try: return open(p, errors='replace').read()
    except OSError: return ''

def load_params(cf):
    P = {}
    for l in read(os.path.join(cf, 'params.env')).splitlines():
        m = re.match(r'\s*([A-Z0-9_]+)=("?)([^"#]*)\2', l)
        if m:
            for part in l.split(';'):
                m2 = re.match(r'\s*([A-Z0-9_]+)=("?)([^"#]*)\2', part)
                if m2: P[m2.group(1)] = m2.group(3).strip()
    return P

def load_predictions(cf, S):
    """-> online {(li, seed): (single, static, tierzk)}, pareto {(T, D, B): ms}, offline {'tierzk': ms, 'bell': ms}"""
    txt = read(os.path.join(cf, 'predictions_numeric.txt')); on = {}; par = {}; off = {}; cur = None
    for l in txt.splitlines():
        m = re.match(r'## S=(\d)', l)
        if m: cur = int(m.group(1)); continue
        if l.startswith('## Pareto'): cur = 'P'; continue
        m = re.match(r'\s*L(\d) [\d.]+ \| (\d+) \|\s+([\d.]+)\s+([\d.]+)\s+([\d.]+) \|', l)
        if m and cur == S: on[(int(m.group(1)), int(m.group(2)))] = tuple(float(m.group(i)) for i in (3, 4, 5)); continue
        m = re.match(r'offline 2\^26 per-proof ms: tierzk \S+ = (\d+); bellperson-style \S+ = (\d+)', l)
        if m and cur == S: off = {'tierzk': float(m.group(1)), 'bell': float(m.group(2))}; continue
        m = re.match(r'\s*stream:(\d+):(\d+)\s+B=1\s+(\d+)\s+B=2\s+(\d+)\s+B=3\s+(\d+)', l)
        if m and cur == 'P':
            for b in (1, 2, 3): par[(int(m.group(1)), int(m.group(2)), b)] = float(m.group(2 + b))
    return on, par, off

def load_gate(cf):
    G = {}
    for l in read(os.path.join(cf, 'gate_labels.txt')).splitlines():
        p = l.split()
        if len(p) >= 3 and p[0].startswith('cf_'):
            d = dict(x.split('=', 1) for x in p[1:] if '=' in x)
            G[p[0]] = d
    return G

def proc_name(out_path):   # runs/g16_<name>_<jobid>.out -> <name>
    b = os.path.basename(out_path)[4:-4]; return b.rsplit('_', 1)[0]

EXPECT = {'on': 3, 't': 3, 'b': 2, 'x': 4}   # result lines expected per process type

def check_process(out_path):
    """P7 for one process. -> (ok, reasons, groth_lines, online_lines)"""
    out = read(out_path); meta = read(out_path[:-4] + '.meta'); name = proc_name(out_path); why = []
    if not re.search(r'^exit=0\s*$', meta, re.M): why.append('meta exit!=0 or missing')
    gl = [kv(l) for l in out.splitlines() if l.startswith('tierzk_groth16,')]
    ol = [kv(l) for l in out.splitlines() if l.startswith('tierzk_online,')]
    for g in gl:
        if g.get('fails') != '0': why.append(f"fails={g.get('fails')} cfg={g.get('cfg')}")
    for o in ol:
        if o.get('msm_mismatch') != '0': why.append(f"msm_mismatch={o.get('msm_mismatch')} cfg={o.get('cfg')}")
    refs = re.findall(r'# reference native .*checks_failed=(\d+)', out)
    if not refs or any(r != '0' for r in refs): why.append('reference checks_failed missing or non-zero')
    if re.search(r'correct=MISMATCH|full-check mismatch|identity mismatch', out): why.append('mismatch text in output')
    kind = 'on' if '_on_' in name else name.rsplit('_', 1)[-1] if '_off_scale_' in name else 'x' if '_off_pareto_' in name else '?'
    n = len(ol) if kind == 'on' else len(gl)
    if kind in EXPECT and n != EXPECT[kind]: why.append(f'expected {EXPECT[kind]} result lines, found {n}')
    return (not why), why, gl, ol

def policy(cfg):
    if cfg.startswith('online-carousel'): return 'tierzk'
    return 'single' if ':b1:' in cfg else 'static'

def frac(xs): return f"{sum(xs)}/{len(xs)}"

def main():
    ap = argparse.ArgumentParser(); ap.add_argument('root'); ap.add_argument('--out', default='cfinal_score.md'); a = ap.parse_args()
    cf = os.path.join(a.root, 'cfinal'); runs = os.path.join(a.root, 'runs')
    P = load_params(cf); S = int(read(os.path.join(cf, 'S_FINAL')).strip() or 0)
    lams = (P['LAMBDAS_S2'] if S == 2 else P['LAMBDAS_S3']).split(); T, D = (int(P['TILE_S2']), int(P['DEPTH_S2'])) if S == 2 else (int(P['TILE_S3']), int(P['DEPTH_S3']))
    seeds = [int(x) for x in P['SEEDS'].split()]; wls = P['WORKLOADS'].split()
    pon, ppar, poff = load_predictions(cf, S); G = load_gate(cf)
    R = []; out = lambda s='': R.append(s)
    out(f"# C-final score (S={S}, tile 2^{T}, D={D}, lambdas {lams})\n")
    # ---------- P7 correctness (computed first: invalid processes are excluded everywhere) ----------
    procs = {}; bad = {}
    for f in sorted(glob.glob(os.path.join(runs, 'g16_cf_*.out'))):
        ok, why, gl, ol = check_process(f); n = proc_name(f); procs[n] = (gl, ol)
        if not ok: bad[n] = why
    pf = read(os.path.join(cf, 'pf_neg.txt')); neg_ok = 'correct=MISMATCH' in pf
    out(f"## P7 correctness\n- processes parsed: {len(procs)}; failing: {len(bad)}; preflight negative test detected: {neg_ok}")
    for n, w in bad.items(): out(f"  - INVALID {n}: {'; '.join(w)}")
    out("- real-circuit proofs: run `zkreal assemble` on real_*_off.txt / real_*_on*.txt (scored separately)")
    p7 = (not bad) and neg_ok; out(f"- **P7 {'HOLDS' if p7 else 'FALSIFIED'}** (any invalid process is excluded from all other analyses)\n")
    valid = {n: v for n, v in procs.items() if n not in bad}
    def excl(n): g = G.get(n, {}); return g.get('gate') == 'exclusive' and g.get('others_at_end') == 'none'
    # ---------- online cells ----------
    cells = {}   # (wl, li, seed) -> {policy: kv}
    for n, (gl, ol) in valid.items():
        m = re.match(r'cf_on_(\w+?)_(\d)_s(\d+)$', n)
        if not m: continue
        key = (m.group(1), int(m.group(2)), int(m.group(3)))
        cells[key] = {policy(o['cfg']): o for o in ol}; cells[key]['_excl'] = excl(n)
    def analyse(sub):
        res = {'P1': True, 'P2': True, 'P3': True, 'P4': True}; L = []
        for w in wls:
            for li, lam in enumerate(lams):
                cs = [cells[(w, li, s)] for s in seeds if (w, li, s) in cells and (sub == 'all' or cells[(w, li, s)]['_excl'])]
                cs = [c for c in cs if all(p in c for p in ('single', 'static', 'tierzk'))]
                if not cs: L.append(f"| {w} | {lam} | 0 | – | – | – | – | – |"); res['P1'] = False; continue
                f = lambda c, p, k: float(c[p][k])
                red = [100 * (f(c, 'static', 'mean_s') - f(c, 'tierzk', 'mean_s')) / f(c, 'static', 'mean_s') for c in cs]
                p1w = [f(c, 'tierzk', 'mean_s') < f(c, 'static', 'mean_s') for c in cs]
                p2w = [f(c, 'tierzk', 'p90_s') < f(c, 'static', 'p90_s') for c in cs]
                p3w = [f(c, 'tierzk', 'thru_per_s') >= 0.95 * f(c, 'static', 'thru_per_s') for c in cs]
                p4b = [f(c, 'single', 'mean_s') > f(c, 'static', 'mean_s') for c in cs]
                sthr = st.median(f(c, 'single', 'thru_per_s') for c in cs)
                need = 4 if len(cs) == 5 else len(cs)   # rule is "4 of 5"; with fewer valid seeds all must hold (reported)
                if sum(p1w) < need: res['P1'] = False
                if li == 1 and st.median(red) < 10: res['P1'] = False
                if li >= 1 and sum(p2w) < need: res['P2'] = False
                if sum(p3w) < need: res['P3'] = False
                if not all(p4b): res['P4'] = False
                if float(lam) >= 0.19 and not sthr < 0.95 * float(lam): res['P4'] = False
                L.append(f"| {w} | {lam} | {len(cs)} | {st.median(red):.1f} ({min(red):.1f}..{max(red):.1f}) | {frac(p1w)} | {frac(p2w)} | {frac(p3w)} | single thru {sthr:.3f}, single>static {frac(p4b)} |")
        return res, L
    for sub in ('all', 'exclusive'):
        res, L = analyse(sub)
        out(f"## Online, {'main analysis (all valid processes)' if sub == 'all' else 'sensitivity (exclusive at start and no other job at end)'}")
        out("| workload | λ | seeds | mean-latency reduction static→TierZK, median (range) % | P1 seeds | P2 seeds (p90) | P3 seeds (thru) | P4 |")
        out("|---|---|---|---|---|---|---|---|"); [out(x) for x in L]
        out(f"- P1 {'HOLDS' if res['P1'] else 'FALSIFIED'}; P2 {'HOLDS' if res['P2'] else 'FALSIFIED'} (rows with λ index ≥1); P3 {'HOLDS' if res['P3'] else 'FALSIFIED'}; P4 {'HOLDS' if res['P4'] else 'FALSIFIED'}\n")
    # ---------- P5 offline vs bellperson-style ----------
    out("## P5 offline 2^26: TierZK vs bellperson-style (q = per_proof_med_ms ratio; check = ratio of ratio_to_native_med)")
    p5 = True
    for w in wls:
        t = valid.get(f'cf_off_scale_26_{w}_t'); b = valid.get(f'cf_off_scale_26_{w}_b')
        if not t or not b: out(f"- {w}: missing/invalid process"); p5 = False; continue
        gt = {g['cfg']: g for g in t[0]}; gb = {g['cfg']: g for g in b[0]}
        ct = f"stream:{T}:{D}:b{S}:hf"; cb = f"stream:26:2:b{S}:hf"
        if ct not in gt or cb not in gb: out(f"- {w}: config line missing"); p5 = False; continue
        q = float(gt[ct]['per_proof_med_ms']) / float(gb[cb]['per_proof_med_ms'])
        qc = float(gt[ct]['ratio_to_native_med']) / float(gb[cb]['ratio_to_native_med'])
        if q > 1.05: p5 = False
        pred = f" (pred q={poff['tierzk'] / poff['bell']:.3f})" if poff and w == 'rnd' else ''
        out(f"- {w}: q={q:.3f}{pred}, check={qc:.3f}; TierZK {float(gt[ct]['per_proof_med_ms']):.0f} ms vs {float(gb[cb]['per_proof_med_ms']):.0f} ms")
    out(f"- **P5 {'HOLDS' if p5 else 'FALSIFIED'}**\n")
    # ---------- P6 model accuracy ----------
    errs = []
    for (w, li, s), c in cells.items():
        if w != 'rnd' or (li, s) not in pon: continue
        _, ps, pt = pon[(li, s)]
        for pol, pv in (('static', ps), ('tierzk', pt)):
            if pol in c: m = float(c[pol]['mean_s']); errs.append((pv - m) / m)
    oerr = []
    for (Tp, Dp, B), pv in ppar.items():
        v = valid.get(f'cf_off_pareto_{Tp}_{Dp}_x')
        if not v: continue
        g = {x['cfg']: x for x in v[0]}.get(f'stream:{Tp}:{Dp}:b{B}:hf')
        if g: m = float(g['per_proof_med_ms']); oerr.append((pv - m) / m)
    def summ(e): return (st.median([abs(x) for x in e]), max(abs(x) for x in e)) if e else (float('nan'), float('nan'))
    mo, xo = summ(errs); mf, xf = summ(oerr)
    p6 = len(errs) == 30 and len(oerr) == 12 and mo <= 0.10 and xo <= 0.25 and mf <= 0.05
    out(f"## P6 model accuracy (rnd)\n- online: n={len(errs)}/30, median |err| {100*mo:.1f}% (≤10%), max {100*xo:.1f}% (≤25%)")
    out(f"- offline Pareto: n={len(oerr)}/12, median |err| {100*mf:.1f}% (≤5%), max {100*xf:.1f}%")
    out(f"- **P6 {'HOLDS' if p6 else 'FALSIFIED'}** (missing cells count as failure)\n")
    # ---------- P8 memory ----------
    vs = read(os.path.join(cf, 'vram_summary.txt')); pk = re.findall(rf'S={S} \S+ online_peak_pid_MiB=(\d+) samples=\d+ measured=(\d)', vs)
    p8 = bool(pk) and all(int(x) < int(P['VRAM_LIMIT_MIB']) and m == '1' for x, m in pk)
    wp = [int(d.get('peak_pid_MiB', 0)) for d in G.values() if d.get('peak_pid_MiB', '').isdigit()]
    out(f"## P8 memory\n- chosen S={S}: online-phase NVML peaks {[int(x) for x, _ in pk]} MiB (limit {P['VRAM_LIMIT_MIB']})")
    out(f"- whole-process NVML peaks over {len(wp)} timed processes: max {max(wp) if wp else 'n/a'} MiB (disclosed: reference build exceeds 24 GiB briefly)")
    out(f"- **P8 {'HOLDS' if p8 else 'FALSIFIED'}**\n")
    nex = sum(1 for n in valid if excl(n)); out(f"## Measurement conditions\n- valid timed processes: {len(valid)}; exclusive at start and alone at end: {nex}")
    open(a.out, 'w').write("\n".join(R) + "\n"); print("\n".join(R))
    json.dump({'S': S, 'P7': p7, 'P5': p5, 'P6': p6, 'P8': p8}, open(a.out.replace('.md', '.json'), 'w'))

if __name__ == '__main__':
    main()
