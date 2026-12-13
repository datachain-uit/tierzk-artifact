"""E12c recalibration between the offline and the online stage on HPC-UIT (PLAN.md 2e), run by the job itself, before the
first online process:   python3 -I tz/model/recal_e12c.py <state dir> <cells.json> <output prefix>
As tz/model/recal_rm.py of E7 (same calibration rule, copied below), for the cfgs loc_k0, nfs_k0 and loc_kmax (kmax read
from <state>/kmax): calibrates the per-tile model from the cfg's own offline traces, computes the capacity C = 1000 / per-proof
ms at B = 2 and the loads lambda = round(rho C, 2), writes <state>/lambdas.tsv, and predicts every online cell: st2
(tz/analysis/e9p2_static_prefetch.py) against TierZK (tierzk_model_rv carousel). The policy the model picks in a cell is the
one with the lower predicted mean. Output <prefix>.txt and .json with their md5."""
import hashlib, json, os, re, statistics as st, sys, time

HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(os.path.dirname(HERE), 'analysis'))
import tierzk_model_rv as R  # noqa: E402
import e9p2_static_prefetch as SP  # noqa: E402

R.check_frozen()
STATE, CELLS, PRE = sys.argv[1], sys.argv[2], sys.argv[3]
cells = json.load(open(CELLS)); KMAX = int(open(os.path.join(STATE, 'kmax')).read().strip())
TR = re.compile(r'# trace lgT=(\d+) B=(\d+) g=(\d+) key=(\d+) rs=([\d.]+) re=([\d.]+) cs=([\d.]+) ce=([\d.]+) res=(\d)')
PO = re.compile(r'cfg=stream:\d+:\d+:b(\d+)[^,]*,.*poly_med_ms=([\d.]+)')


def calibrate_split(path):   # identical to tz/model/recal_rm.py
    per = {0: {}, 1: {}}; reads = {0: [], 1: []}; polys = []; b2 = None
    for l in open(path, errors='replace'):
        m = TR.match(l)
        if m:
            lgT, B, g, k = map(int, m.groups()[:4]); rs, re_, cs, ce = map(float, m.groups()[4:8]); r = int(m.group(9))
            per[r].setdefault(k, []).append((ce - cs) / B); reads[r].append(re_ - rs); continue
        m = PO.search(l)
        if m: polys.append(float(m.group(2)) / int(m.group(1)))
        if l.startswith('tierzk_groth16,') and 'cfg=stream:24:2:b2:hf,' in l:
            b2 = float(re.search(r'per_proof_med_ms=([\d.]+)', l).group(1))
    def cal(r):
        if not per[r]: return None
        return {'lgT_range': [24, 24], 'read_ms': {'24': st.median(reads[r])}, 'poly_ms': st.median(polys),
                'g': {str(k): {'a': 0.0, 'b': 0.0, 'points': {'24': st.median(v)}} for k, v in per[r].items()}}
    c0, c1 = cal(0), cal(1)
    return (c0 or c1), (c1 or c0), b2


def resident(cfg): return R.resident(24, KMAX) if cfg == 'loc_kmax' else set()


out = []; P = out.append
J = {'state': STATE, 'kmax': KMAX, 'cells_md5': R.md5(CELLS), 'model_rv_md5': R.md5(os.path.join(HERE, 'tierzk_model_rv.py')),
     'st2_model_md5': R.md5(SP.__file__), 'recal_md5': R.md5(os.path.abspath(__file__)),
     'written': time.strftime('%Y-%m-%dT%H:%M:%S%z'), 'cfg': {}, 'cells': []}
P(f'# E12c PREDICTIONS (H200 MIG 2g.35gb), written {J["written"]} before the first online process; kmax {KMAX}; recal_e12c.py '
  f'{J["recal_md5"][:8]}, tierzk_model_rv.py {J["model_rv_md5"][:8]}, e9p2_static_prefetch.py {J["st2_model_md5"][:8]}, cells {J["cells_md5"][:8]}')
lam_rows = []
for cfg in sorted({c['cfg'] for c in cells}):
    cm, cr, b2 = calibrate_split(os.path.join(STATE, 'off', f'{cfg}.out'))
    assert cm and b2, f'{cfg}: no traces or no B=2 summary line'
    K = resident(cfg); rm, Rt, Mt = R.r_over_m(cm, cr, 26, 24, K); cap = 1000.0 / b2
    J['cfg'][cfg] = dict(K=sorted(K), rm=rm, read_ms=Rt, msm_ms=Mt, b2_ms=b2, cap=cap, cal_stream=cm, cal_res=cr,
                         model_b2_ms=R.offline_rv(cm, cr, 26, 24, 2, 2, K))
    P(f'{cfg}: k {len(K)}, measured B=2 {b2:.1f} ms/proof, capacity {cap:.4f}/s; model B=2 {J["cfg"][cfg]["model_b2_ms"]:.1f} ms; '
      f'R/M {rm:.3f} (reads {Rt:.0f} ms, MSM {Mt:.0f} ms), POLY {cm["poly_ms"]:.0f} ms')
    for rho in sorted({c['rho'] for c in cells if c['cfg'] == cfg}):
        lam_rows.append((cfg, rho, round(float(rho) * cap, 3)))
with open(os.path.join(STATE, 'lambdas.tsv'), 'w') as f:
    for cfg, rho, lam in lam_rows: f.write(f'{cfg} {rho} {lam:.3f}\n')
lam = {(c, r): l for c, r, l in lam_rows}
for c in cells:
    C = J['cfg'][c['cfg']]; K = set(C['K']); l = lam[(c['cfg'], c['rho'])]
    a = SP.static_streamed_prefetch(C['cal_stream'], C['cal_res'], K, l, int(c['seed']))
    b, _ = R.online_rv(C['cal_stream'], C['cal_res'], 26, 24, 2, 2, 'carousel', l, 50, int(c['seed']), K)
    J['cells'].append(dict(c, lam=l, st2_s=a, tierzk_s=b, red=100 * (1 - b / a)))
groups = {}
for c in J['cells']: groups.setdefault((c['cfg'], c['rho']), []).append(c['red'])
P('# cell: predicted reduction of TierZK against st2, median (range) over seeds; pick = policy the model chooses')
for (cfg, rho), v in sorted(groups.items()):
    P(f'  {cfg} rho={rho} lambda={lam[(cfg, rho)]:.3f}: {st.median(v):+.1f}% ({min(v):+.1f}..{max(v):+.1f}), {len(v)} seeds, '
      f'pick {"TierZK" if st.median(v) > 0 else "st2"}')
open(PRE + '.txt', 'w').write('\n'.join(out) + '\n'); json.dump(J, open(PRE + '.json', 'w'), indent=1)
print('\n'.join(out))
print(f'recal_ok=1 txt_md5={R.md5(PRE + ".txt")} json_md5={R.md5(PRE + ".json")}')
