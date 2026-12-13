"""Score E12c (HPC-UIT, H200 MIG 2g.35gb) against P-C1 to P-C3 (PLAN.md section 2e).
    python3 -I tz/analysis/score_e12c.py <E12c results dir> <pred_e12c_full.json, written in the job> <E12a score json> <out prefix>
Primary analysis: processes with status ok and msm_mismatch = 0 in both policies (no idle gate on this machine: foreign GPU
processes visible to the job are reported, not excluded). Reduction = 100 (1 - TierZK mean / st2 mean)."""
import csv, glob, hashlib, json, os, re, statistics as st, sys
RD, PRED, SA, OUT = sys.argv[1:5]
pred = json.load(open(PRED)); sa = json.load(open(SA)) if os.path.exists(SA) else {}
CFGS = ['loc_k0', 'loc_kmax', 'nfs_k0']; RHOS = ['0.45', '0.65', '0.85']
L = []; P = L.append; md5 = lambda p: hashlib.md5(open(p, 'rb').read()).hexdigest()
runs = []
for f in sorted(glob.glob(os.path.join(RD, '*_on_*.csv'))):
    for r in csv.DictReader(open(f)):
        m = re.match(r'^on_(loc_k0|loc_kmax|nfs_k0)_r([0-9.]+)_s(\d+)$', r['bench'])
        if not m: continue
        lg = glob.glob(os.path.join(RD, 'logs', f'*_{r["bench"]}_r0.out')); mism = 0; npol = 0
        if lg:
            for ln in open(lg[0]):
                if ln.startswith('tierzk_online'):
                    npol += 1; mm = re.search(r'msm_mismatch=(\d+)', ln); mism += int(mm.group(1)) if mm else 1
        ok = r['status'] == 'ok' and mism == 0 and npol == 2
        runs.append(dict(cfg=m[1], rho=m[2], seed=int(m[3]), ok=ok, mism=mism, foreign=r.get('metric_foreign', ''),
                         red=float(r['metric_reduction_pct'] or 'nan')))
valid = [r for r in runs if r['ok']]
P(f'# E12c SCORE (tierzk_tc, H200 MIG 2g.35gb, kmax {pred["kmax"]}). results {RD}; predictions {os.path.basename(PRED)} md5 '
  f'{md5(PRED)[:8]} written {pred["written"]}; score_e12c.py md5 {md5(__file__)[:8]}')
P(f'processes {len(runs)} of 45; valid {len(valid)}; with MSM mismatch {sum(r["mism"] > 0 for r in runs)}; '
  f'with foreign GPU processes visible {sum(r["foreign"] in ("1", "1.0") for r in runs)}')
pc1 = len(runs) == len(valid) == 45; P(f'P-C1 {"HOLDS" if pc1 else "FAILS"} (every proof equals the reference in every process)')
reg = {}
for c in pred['cells']: reg.setdefault((c['cfg'], c['rho']), []).append(c['red'])
P('## P-C2 policy choice (ties: |median| < 1 point)')
right = wrong = ties = 0; C = {}
for cfg in CFGS:
    for rho in RHOS:
        v = [r['red'] for r in valid if r['cfg'] == cfg and r['rho'] == rho]
        if not v: continue
        med = st.median(v); rm = st.median(reg[(cfg, rho)])
        C[f'{cfg}_{rho}'] = dict(med=med, n=len(v), fav=sum(x > 0 for x in v), model=rm, rm=pred['cfg'][cfg]['rm'])
        verdict = 'tie' if abs(med) < 1 else ('right' if (rm > 0) == (med > 0) else 'wrong')
        right += verdict == 'right'; wrong += verdict == 'wrong'; ties += verdict == 'tie'
        P(f'{cfg:8s} rho={rho} R/M {pred["cfg"][cfg]["rm"]:.3f}: measured {med:+6.1f}% (TierZK faster {sum(x > 0 for x in v)}/{len(v)}), '
          f'model {rm:+6.1f}% -> {verdict}')
pc2 = wrong <= 1 and (right + wrong + ties) == 9
P(f'right {right}, wrong {wrong}, ties {ties}; P-C2 {"HOLDS" if pc2 else "FAILS"}')
P('## P-C3 the rule across machines (R/M* of uitgpu against st2 from E12a; cfgs within 0.1 of R/M* not scored)')
pc3 = None
if sa.get('rmstar'):
    sc = ok3 = 0
    for k, v in C.items():
        cfg, rho = k.rsplit('_', 1); star = sa['rmstar'].get(rho)
        if star is None: P(f'{k}: no uitgpu R/M* at this load'); continue
        if abs(v['rm'] - star) < 0.1: P(f'{k}: R/M {v["rm"]:.3f} within 0.1 of {star:.3f}: not scored'); continue
        want = v['rm'] > star; got = v['med'] > 0; sc += 1; ok3 += want == got
        P(f'{k}: R/M {v["rm"]:.3f} {"above" if want else "below"} uitgpu R/M* {star:.3f}; TierZK faster: {got} -> {"right" if want == got else "wrong"}')
    pc3 = sc > 0 and ok3 == sc; P(f'scored {sc}, right {ok3}; P-C3 {"HOLDS" if pc3 else ("FAILS" if sc else "NOT SCORED")}')
else:
    P('E12a score not available yet: P-C3 pending')
J = {'cells': C, 'P': {'C1': pc1, 'C2': pc2, 'C3': pc3}, 'n_valid': len(valid), 'n_runs': len(runs)}
open(OUT + '.txt', 'w').write('\n'.join(L) + '\n'); json.dump(J, open(OUT + '.json', 'w'), indent=1); print('\n'.join(L))
