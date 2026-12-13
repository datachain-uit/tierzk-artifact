"""The E11 throughput rule (TightLLM port, PLAN.md 2d: both policies tie in throughput, so it falls back to static
batching) scored on the E12a and E12c cells, whose static baseline is st2. A cell counts as wrong for a rule when the
measured median reduction of TierZK against st2 points the other way by more than 1 point (ties as P-RM6, P-F5, P-C2).
    python3 -I tz/analysis/e11_on_e12.py <score_e12a.json> <score_e12c.json>"""
import json, sys
A, C = (json.load(open(p))['cells'] for p in sys.argv[1:3])
for name, cells, model_key in (('E12a uitgpu', A, 'reg'), ('E12c H200 MIG', C, 'model')):
    n = len(cells); faster_tz = sum(v['med'] > 1 for v in cells.values()); ties = sum(abs(v['med']) < 1 for v in cells.values())
    sel_wrong = sum(abs(v['med']) >= 1 and (v[model_key] > 0) != (v['med'] > 0) for v in cells.values())
    print(f'{name}: cells {n}, ties {ties}; throughput rule (always static) wrong {faster_tz}; calibrated selector wrong {sel_wrong}')
