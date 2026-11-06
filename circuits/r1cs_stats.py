import struct, sys, collections
def sections(path, magic):
    b = open(path, 'rb').read(); assert b[:4] == magic, path
    ver, ns = struct.unpack_from('<II', b, 4); off = 12; S = {}
    for _ in range(ns):
        t, sz = struct.unpack_from('<IQ', b, off); off += 12; S[t] = (off, sz); off += sz
    return b, S
def stats(name):
    b, S = sections(f'{name}.r1cs', b'r1cs'); o, _ = S[1]
    n8, = struct.unpack_from('<I', b, o); p = int.from_bytes(b[o+4:o+4+n8], 'little'); o += 4 + n8
    nW, nOut, nPubIn, nPrvIn = struct.unpack_from('<IIII', b, o); nLab, m = struct.unpack_from('<QI', b, o + 16)
    R = pow(2, 8*n8, p)
    o, _ = S[2]; nnz = {k: collections.Counter() for k in 'ABC'}; coef = collections.Counter()
    for _ in range(m):
        for k in 'ABC':
            c, = struct.unpack_from('<I', b, o); o += 4; nnz[k][c] += 1
            for _ in range(c):
                v = int.from_bytes(b[o+4:o+4+n8], 'little'); o += 4 + n8
                coef['1' if v in (1, R % p) else '-1' if v in (p-1, (p-R) % p) else 'small(<2^32)' if v < 2**32 or p - v < 2**32 else 'large'] += 1
    wb, WS = sections(f'{name}.wtns', b'wtns'); wo, _ = WS[1]; wn8, = struct.unpack_from('<I', wb, wo); nWit, = struct.unpack_from('<I', wb, wo + 4 + wn8)
    wo, _ = WS[2]; cls = collections.Counter()
    for i in range(nWit):
        v = int.from_bytes(wb[wo + i*wn8: wo + (i+1)*wn8], 'little')
        cls['0' if v == 0 else '1' if v == 1 else '<2^32' if v < 2**32 else '<2^64' if v < 2**64 else 'p-small' if p - v < 2**32 else 'full'] += 1
    tot = sum(cls.values())
    print(f'== {name}: constraints m={m}, wires={nW}, public out/in={nOut}/{nPubIn}, private in={nPrvIn}')
    for k in 'ABC':
        c = nnz[k]; mean = sum(a*b for a, b in c.items()) / m; top = ', '.join(f'{a}:{100*b/m:.1f}%' for a, b in sorted(c.items(), key=lambda x: -x[1])[:5])
        print(f'   nnz/row {k}: mean {mean:.2f}; most common {top}')
    ct = sum(coef.values()); print('   coefficients: ' + ', '.join(f'{k} {100*v/ct:.1f}%' for k, v in coef.most_common()))
    print('   witness values: ' + ', '.join(f'{k} {100*v/tot:.1f}%' for k, v in sorted(cls.items(), key=lambda x: -x[1])))
for n in sys.argv[1:]: stats(n)
