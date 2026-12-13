"""With no resident tile, tierzk_model_rv reproduces the frozen tierzk_model2 (offline and online, both policies)."""
import json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import tierzk_model2 as M
import tierzk_model_rv as R

R.check_frozen()
cal = json.load(open(os.path.join(HERE, 'calib.json')))
worst = 0.0; n = 0
for B in (1, 2, 3):
    for D in (2, 3):
        a = M.offline(cal, 26, 24, D, B); b = R.offline_rv(cal, cal, 26, 24, D, B, set())
        worst = max(worst, abs(a - b) / a); n += 1
for pol in ('static', 'carousel'):
    for lam in (0.15, 0.21, 0.28):
        for sd in (101, 103, 107, 109, 113):
            a = M.online(cal, 26, 24, 2, 2, pol, lam, 50, sd); b, _ = R.online_rv(cal, cal, 26, 24, 2, 2, pol, lam, 50, sd, set())
            worst = max(worst, abs(a - b) / a); n += 1
assert worst < 1e-12, worst
G = len(M.ring(26, 24, 5))
assert R.resident(G, 0) == set() and R.resident(G, G) == set(range(G)) and all(len(R.resident(G, k)) == k for k in range(G + 1))
print(f'test_model_rv: OK ({n} comparisons, largest relative difference {worst:.1e}); resident() gives k positions for k = 0..{G}')
