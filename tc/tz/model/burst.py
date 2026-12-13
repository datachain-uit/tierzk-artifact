"""Bursty arrivals of experiment E10 (tierzk_tc), the same sequence as binary v13p5 with TZ_ARRCV2=cv2.

Renewal arrivals whose gaps are balanced-means hyperexponential (H2) with squared coefficient of variation cv2:
p1 = (1 + sqrt((cv2-1)/(cv2+1)))/2, rates mu1 = 2 p1 lambda and mu2 = 2 (1-p1) lambda. Per gap one splitmix64 uniform
picks the phase (u < p1: mu1) and the next one draws the exponential; the stream and the TZ_NORM rescaling are those of
tierzk_model2.arrivals (Poisson), which h2(1, ...) returns unchanged.
"""
import math
import tierzk_model2 as M

POISSON = M.arrivals


def uniforms(seed):
    mask = (1 << 64) - 1; st = seed
    while True:
        st = (st + 0x9e3779b97f4a7c15) & mask; z = st
        z = ((z ^ (z >> 30)) * 0xbf58476d1ce4e5b9) & mask; z = ((z ^ (z >> 27)) * 0x94d049bb133111eb) & mask; z ^= z >> 31
        yield (z >> 11) * (1.0 / 9007199254740992.0)


def h2(cv2, lam, n, seed, norm=True):
    if cv2 <= 1:
        return POISSON(lam, n, seed, norm)
    p1 = 0.5 * (1.0 + math.sqrt((cv2 - 1.0) / (cv2 + 1.0))); mu1, mu2 = 2.0 * p1 * lam, 2.0 * (1.0 - p1) * lam
    u = uniforms(seed); t = 0.0; out = []
    for _ in range(n):
        u1 = next(u); u2 = next(u)
        t += -math.log(1.0 - u2) / (mu1 if u1 < p1 else mu2) * 1000.0; out.append(t)
    if norm:
        sc = (n / lam * 1000.0) / out[-1]; out = [x * sc for x in out]
    return out


class using:
    """Context manager: tierzk_model2.arrivals draws H2 arrivals with this cv2 inside the block (cv2 = 1: Poisson)."""
    def __init__(self, cv2):
        self.cv2 = cv2

    def __enter__(self):
        M.arrivals = lambda lam, n, seed, norm=True: h2(self.cv2, lam, n, seed, norm)

    def __exit__(self, *a):
        M.arrivals = POISSON
