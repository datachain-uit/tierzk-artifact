"""Checks the streamed prefetch of one v13p6 process (E12a): the static configuration must print its "# prefetch: streamed"
line once, with the first D ring positions that are not resident under the cell's placement.
    python3 -I tz/run/pfcheck.py <process output> <cfg: even_k<k>|block_k<k>> [G] [D]
Ring of G positions in H-first order; even: position g is resident iff floor((g+1)k/G) > floor(gk/G); block: g < k."""
import sys

f, cfg = sys.argv[1], sys.argv[2]
G = int(sys.argv[3]) if len(sys.argv) > 3 else 24
D = int(sys.argv[4]) if len(sys.argv) > 4 else 2
kind, k = cfg.rsplit('_k', 1)
k = min(int(k), G)
res = (lambda g: ((g + 1) * k) // G > (g * k) // G) if kind == 'even' else (lambda g: g < k)
want = [g for g in range(G) if not res(g)][:D]
want_s = ':'.join(map(str, want)) or 'none'
got = [l.split('positions=', 1)[1].strip() for l in open(f, errors='replace') if l.startswith('# prefetch: streamed')]
ok = len(got) == 1 and got[0] == want_s
print(f'prefetch_want={want_s} prefetch_got={",".join(got) or "missing"} pf_ok={int(ok)}')
