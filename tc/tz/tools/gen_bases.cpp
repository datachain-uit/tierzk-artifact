// gen_bases: write n BLS12-381 G1 affine points (sppark layout: X,Y Montgomery 48B each) to a file.
#include <blst.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <vector>
#include <random>
#include <chrono>
struct hdr_t { char magic[8]; uint64_t n; uint64_t k; uint64_t seed; uint64_t point_sz; uint64_t reserved[3]; };
int main(int argc, char** argv) {
  if (argc < 3) { fprintf(stderr, "usage: gen_bases <lg_n> <out_path> [k_lg=14] [seed=1]\n"); return 1; }
  int lg = atoi(argv[1]); const char* out = argv[2];
  int klg = argc > 3 ? atoi(argv[3]) : 14; uint64_t seed = argc > 4 ? strtoull(argv[4], 0, 10) : 1;
  uint64_t n = 1ull << lg, k = 1ull << klg;
  auto t0 = std::chrono::steady_clock::now();
  std::mt19937_64 rng(seed);
  std::vector<blst_p1_affine> distinct(k);
  for (uint64_t i = 0; i < k; i++) {
    uint8_t sc[32]; for (auto& b : sc) b = (uint8_t)rng();
    blst_p1 p; blst_p1_mult(&p, blst_p1_generator(), sc, 255);
    blst_p1_to_affine(&distinct[i], &p);
  }
  double tgen = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
  FILE* f = fopen(out, "wb"); if (!f) { perror("fopen"); return 1; }
  hdr_t h{}; memcpy(h.magic, "TZKBASE2", 8); h.n = n; h.k = k; h.seed = seed; h.point_sz = sizeof(blst_p1_affine);
  fwrite(&h, sizeof h, 1, f); { std::vector<char> pad(4096 - sizeof h, 0); fwrite(pad.data(), 1, pad.size(), f); }
  const uint64_t chunk = 1ull << 16;
  std::vector<blst_p1_affine> buf(chunk);
  for (uint64_t off = 0; off < n; off += chunk) {
    uint64_t m = n - off < chunk ? n - off : chunk;
    for (uint64_t j = 0; j < m; j++) buf[j] = distinct[(uint64_t)rng() & (k - 1)];
    if (fwrite(buf.data(), sizeof(blst_p1_affine), m, f) != m) { perror("fwrite"); return 1; }
  }
  fclose(f);
  double tall = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
  printf("wrote %s: n=2^%d (%llu points, %.1f MiB) k=2^%d seed=%llu point_sz=%zu gen=%.1fs total=%.1fs\n",
         out, lg, (unsigned long long)n, n * sizeof(blst_p1_affine) / 1048576.0, klg, (unsigned long long)seed, sizeof(blst_p1_affine), tgen, tall);
  return 0;
}
