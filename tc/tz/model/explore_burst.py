"""Design step for a possible E10 (tierzk_tc): does burstier arrival change the gain of the cooperative key scan?
Not a registered prediction. The frozen model and calibration are imported unchanged (md5 checked); only the arrival
generator is swapped: renewal arrivals with hyperexponential (H2, balanced means) gaps of squared coefficient of
variation CV2, splitmix64 uniforms as in tierzk_model2.arrivals, rescaled to the exact rate as TZ_NORM does.
CV2 = 1 uses the frozen Poisson generator itself.
    python3 -I tz/model/explore_burst.py <output prefix>
"""
import json, math, os, sys, statistics as st

HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import tierzk_model2 as M            # noqa: E402
import tierzk_model_rv as R          # noqa: E402

R.check_frozen()
IN = os.path.join(os.path.dirname(HERE), 'inputs')
cal = json.load(open(os.path.join(HERE, 'calib.json')))
cal_res = M.calibrate([os.path.join(IN, 'g16_p2_kv_off_x_161.out')])
LGN, LGT, D, S, NARR = 26, 24, 2, 2, 50
G = len(M.ring(LGN, LGT, 5))
SEEDS = (101, 103, 107, 109, 113, 127, 131, 137, 139, 149)
RHOS = (0.45, 0.65, 0.85)
CV2S = (1, 4, 9)
LEVELS = (0, 16, 20, 24)
POISSON = M.arrivals


def splitmix_uniforms(seed):
    MASK = (1 << 64) - 1; st_ = seed
    while True:
        st_ = (st_ + 0x9e3779b97f4a7c15) & MASK; z = st_
        z = ((z ^ (z >> 30)) * 0xbf58476d1ce4e5b9) & MASK; z = ((z ^ (z >> 27)) * 0x94d049bb133111eb) & MASK; z ^= z >> 31
        yield (z >> 11) * (1.0 / 9007199254740992.0)


def h2_arrivals(cv2):
    def gen(lam, n, seed, norm=True):
        if cv2 == 1:
            return POISSON(lam, n, seed, norm)
        p1 = 0.5 * (1 + math.sqrt((cv2 - 1) / (cv2 + 1))); p2 = 1 - p1
        mu1, mu2 = 2 * p1 * lam, 2 * p2 * lam
        u = splitmix_uniforms(seed); t = 0.0; out = []
        for _ in range(n):
            mu = mu1 if next(u) < p1 else mu2
            t += -math.log(1.0 - next(u)) / mu * 1000.0; out.append(t)
        if norm:
            sc = (n / lam * 1000.0) / out[-1]; out = [x * sc for x in out]
        return out
    return gen


out = []; P = lambda s='': out.append(s); J = {}
P(f'# E10 design step: H2 renewal arrivals, CV2 in {CV2S}; levels even k in {LEVELS}; rho in {RHOS}; {len(SEEDS)} seeds, '
  f'{NARR} proofs, S={S}. Reduction = 1 - TierZK mean / static mean, per seed; median (min..max).')
for k in LEVELS:
    K = R.resident(G, k); rm, _, _ = R.r_over_m(cal, cal_res, LGN, LGT, K)
    b2 = R.offline_rv(cal, cal_res, LGN, LGT, D, 2, K); cap = 1000.0 / b2
    for rho in RHOS:
        lam = round(rho * cap, 2); line = []
        for cv2 in CV2S:
            M.arrivals = h2_arrivals(cv2)
            red, ws, wt = [], [], []
            for s in SEEDS:
                ms, evs = R.online_rv(cal, cal_res, LGN, LGT, D, S, 'static', lam, NARR, s, K)
                mt, evt = R.online_rv(cal, cal_res, LGN, LGT, D, S, 'carousel', lam, NARR, s, K)
                red.append(100.0 * (1 - mt / ms)); ws.append(ms); wt.append(mt)
            M.arrivals = POISSON
            J[f'k{k}_r{rho}_cv{cv2}'] = dict(rm=rm, lam=lam, red=red, static_s=ws, tierzk_s=wt)
            line.append(f'CV2={cv2}: {st.median(red):5.1f}% ({min(red):5.1f}..{max(red):5.1f}) '
                        f'static {st.median(ws):5.2f} s')
        P(f'  k={k:2d} R/M {rm:.2f} rho={rho} lam={lam:.2f}: ' + ' | '.join(line))
pre = sys.argv[1] if len(sys.argv) > 1 else 'explore_burst_out'
open(pre + '.txt', 'w').write('\n'.join(out) + '\n'); json.dump(J, open(pre + '.json', 'w'), indent=1)
print('\n'.join(out))
