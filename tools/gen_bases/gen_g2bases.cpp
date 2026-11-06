// gen_g2bases: synthetic BLS12-381 G2 base file for TierZK (TZKBASE2 header, point_sz=192, blst affine layout).
// P_i = S + i*Q with S = s*G2, Q = q*G2 (s, q from the seed): distinct, valid points; MSM cost does not depend on their values.
// Usage: gen_g2bases <out.bin> <log2 n> [seed]
#include <blst.h>
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <vector>
static uint64_t sm(uint64_t& st) { uint64_t z = (st += 0x9e3779b97f4a7c15ull); z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ull; z = (z ^ (z >> 27)) * 0x94d049bb133111ebull; return z ^ (z >> 31); }
int main(int argc, char** argv) {
    if (argc < 3) { fprintf(stderr, "usage: %s out.bin log2n [seed]\n", argv[0]); return 1; }
    int lg = atoi(argv[2]); uint64_t seed = argc > 3 ? strtoull(argv[3], nullptr, 10) : 20261101; size_t n = (size_t)1 << lg;
    FILE* f = fopen(argv[1], "wb"); if (!f) { perror("open"); return 1; }
    struct { char magic[8]; uint64_t n, k, seed, point_sz, reserved[3]; } h; memset(&h, 0, sizeof h);
    memcpy(h.magic, "TZKBASE2", 8); h.n = n; h.seed = seed; h.point_sz = 192;
    std::vector<char> hdr(4096, 0); memcpy(hdr.data(), &h, sizeof h); fwrite(hdr.data(), 1, 4096, f);
    uint64_t st = seed; uint64_t v1[4] = {sm(st), sm(st), sm(st), sm(st) & 0x0fffffffffffffffull}, v2[4] = {sm(st), sm(st), sm(st), sm(st) & 0x0fffffffffffffffull};
    blst_scalar s1, s2; blst_scalar_from_uint64(&s1, v1); blst_scalar_from_uint64(&s2, v2);
    blst_p2 P, Q; blst_p2_mult(&P, blst_p2_generator(), s1.b, 255); blst_p2_mult(&Q, blst_p2_generator(), s2.b, 255);
    const size_t CH = (size_t)1 << 20; std::vector<blst_p2> J(CH); std::vector<blst_p2_affine> A(CH);
    for (size_t done = 0; done < n; done += CH) {
        size_t m = std::min(CH, n - done);
        for (size_t i = 0; i < m; i++) { J[i] = P; blst_p2 t; blst_p2_add_or_double(&t, &P, &Q); P = t; }
        const blst_p2* pp[2] = {J.data(), nullptr}; blst_p2s_to_affine(A.data(), pp, m);
        if (fwrite(A.data(), sizeof(blst_p2_affine), m, f) != m) { perror("write"); return 1; }
        fprintf(stderr, "\r%zu/%zu", done + m, n);
    }
    fclose(f); fprintf(stderr, "\nwrote %s: %zu G2 points (%zu bytes + 4096 header)\n", argv[1], n, n * sizeof(blst_p2_affine));
    static_assert(sizeof(blst_p2_affine) == 192, "G2 affine size"); return 0;
}
