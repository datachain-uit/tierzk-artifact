"""Writes the model-v2 numeric predictions for C-final (rnd workload, the only calibrated one) to predictions_numeric.txt."""
import json, statistics as stt, hashlib; from tierzk_model2 import *
cal = json.load(open('calib.json')); seeds = [101, 103, 107, 109, 113]
CFG = {3: (25, 3, [0.20, 0.29, 0.37]), 2: (24, 2, [0.15, 0.21, 0.28])}
L = [f"# model v2 predictions; calib.json md5 {hashlib.md5(open('calib.json','rb').read()).hexdigest()}; model md5 {hashlib.md5(open('tierzk_model2.py','rb').read()).hexdigest()}"]
for S, (T, D, lams) in CFG.items():
    L.append(f"\n## S={S} (used iff the vram rule gives S={S}): tile 2^{T}, D={D}")
    L.append(f"offline 2^26 per-proof ms: tierzk stream:{T}:{D}:b{S} = {offline(cal,26,T,D,S):.0f}; bellperson-style stream:26:2:b{S} = {offline(cal,26,26,2,S):.0f}; single-proof stream:{T}:{D}:b1 = {offline(cal,26,T,D,1):.0f}")
    L.append("online mean latency (s), 50 arrivals, rnd: load lambda | seed | single(b1,warm) static(bS,warm) tierzk(S) | static->tierzk reduction")
    for li, lam in enumerate(lams):
        red = []
        for sd in seeds:
            s1 = online(cal,26,T,D,1,'static',lam,50,sd); sb = online(cal,26,T,D,S,'static',lam,50,sd); tz = online(cal,26,T,D,S,'carousel',lam,50,sd)
            red.append(100*(sb-tz)/sb); L.append(f"  L{li} {lam:.2f} | {sd} | {s1:7.2f} {sb:7.2f} {tz:7.2f} | {red[-1]:5.1f}%")
        L.append(f"  L{li} {lam:.2f} | median reduction {stt.median(red):.1f}%  (range {min(red):.1f} .. {max(red):.1f}%)")
L.append("\n## Pareto 2^26 (rnd), per-proof ms predicted (tile 2^23 is outside the calibrated range: no prediction)")
for T in (24, 25):
    for D in (2, 3):
        L.append(f"  stream:{T}:{D}  B=1 {offline(cal,26,T,D,1):6.0f}  B=2 {offline(cal,26,T,D,2):6.0f}  B=3 {offline(cal,26,T,D,3):6.0f}")
open('predictions_numeric.txt', 'w').write("\n".join(L) + "\n"); print("\n".join(L))
