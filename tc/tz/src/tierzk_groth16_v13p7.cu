// v13p7 (2026-12-11, tierzk_tc experiment E12b): v13p6 + cfg flag "po" for online-carousel (TierZK-PO). A proof taken into a free
//   slot hands its POLY to a worker thread that runs it on a second CUDA stream, so the key scan of the proofs in flight goes on;
//   the proof joins the scan at the first tile boundary after its POLY ends (join_tile in its event line). While no proof is in
//   flight the ring does not advance, as in the carousel. During a po configuration exec_tile does not call
//   cudaDeviceSynchronize, which would wait for the POLY stream: msm_t::invoke already ends with the sync of its own streams.
//   The worker clears the slot's H vector before POLY, so a proof that joined before its POLY ended would fail the reference
//   check; TZ_PO_EARLY=1 (negative test only) makes the worker report the POLY as ended before running it.
//   Without the flag the program behaves exactly as v13p6.
// v13p6 (2026-12-11, tierzk_tc experiment E12a): v13p5 + TZ_PREFETCH=streamed. The warm prefetch of static batching (cfg flag w)
//   reads, during the idle time after a pass, the first D streamed (not resident) tiles of the next pass in ring order, instead of
//   the first D ring positions, which may be resident and then cost nothing. In that pass the i-th streamed tile uses ring buffer
//   i mod D (resident tiles use none), the reader skips the prefetched tiles and keeps the window of D ring positions of v13p5.
//   Prints "# prefetch: streamed ..." once per static configuration. Without TZ_PREFETCH (or with any other value) the program
//   behaves exactly as v13p5.
// v13p5 (2026-12-06, tierzk_tc experiment E10): v13p4 + TZ_ARRCV2=c. With c > 1 the online arrivals are a renewal process whose gaps
//   are balanced-means hyperexponential (H2) with squared coefficient of variation c: p1 = (1 + sqrt((c-1)/(c+1)))/2, rates
//   mu1 = 2 p1 lambda and mu2 = 2 (1-p1) lambda; per gap one splitmix64 uniform picks the phase (u < p1: mu1), the next one draws
//   the exponential. Same seed stream and TZ_NORM rescaling as the Poisson arrivals; prints "# arrivals: h2 ...". Without
//   TZ_ARRCV2 (or with c <= 1) the program behaves exactly as v13p4.
// v13p4 (2026-12-06, tierzk_tc experiment E7): v13p3 + TZ_KEYVRAM_TILES=k. Only k of the G ring tiles of the largest tile size are held in
//   device memory, evenly spaced over the H-first ring order: ring position g is resident iff floor((g+1)k/G) > floor(gk/G). Their reads
//   become no-ops and their MSMs read the points in place, as TZ_KEYVRAM=1 does for every tile (TZ_KEYVRAM=1 is now k = G).
//   TZ_KEYVRAM_TILES=block:k holds the first k ring positions instead (H, A, B1, L, then B2: k = 16 is the whole G1 part). Streamed
//   tiles use the D ring buffers as before. Trace lines end with res=0/1; event lines end with take_ms (the proof leaves the queue:
//   batch start for static batching, start of POLY for the carousel). Without TZ_KEYVRAM_TILES the program computes and schedules exactly
//   as v13p3; only the two output fields are added.
// v13p3 (2026-11-03): v13p2 + cfg flag "cb" for online-carousel (admission only at key-component boundaries; campaign P3). Without "cb" identical to v13p2.
// v13p2 (2026-11-02): v13 + two switches for the post-hoc campaign P2 only; without them the program behaves exactly as v13.
//   TZ_NODIRECT=1: open the key files without O_DIRECT (reads go through the page cache: "fast storage").
//   TZ_KEYVRAM=1 : after the reference run, copy every key tile (G1 and G2) of the largest tile size to device memory once; tile reads
//                  become no-ops and tile MSMs read their points from device memory ("key in device memory"). The native/reference
//                  path still reads from storage, so every result is still checked against an independently read key.
// v13 (2026-11-01): + B in G2 as a fifth ring component (TZ_G2=<file>), unified tile sequence, TZ_NORM arrival normalization. v12 (2026-11-01): + per-proof event log (TZ_EVENTS=1), per-configuration device-memory peak (vram_cfg_MiB), TZ_FREE_REF=1 frees the native reference MSM context. v11 (2026-10-31): + TZ_EXT=<dir> validation mode (real proving key/witness/H from arkworks; prints MSM sums). v10b (2026-10-31): + cfg flag "w" (warm online-greedy baseline). v10: cfg flag "dt" = device-resident tile (one H2D copy per tile instead of one per proof). Everything else as v9.
// tierzk_groth16.cu (v1): synthetic Groth16-shaped prover pipeline on top of sppark (BLS12-381, G1 only).
// POLY phase per proof: 3 spMVM (synthetic R1CS, k nnz/row) -> 3 iNTT -> 3 coset NTT -> pointwise (a*b-c)/Z_H(coset) -> coset iNTT = H.
// MSM phase: 4 G1 MSMs per proof (keys a,b,l with witness scalars; key h with H coefficients), keys streamed from disk.
// Usage: tierzk_groth16 <key.bin|k1,k2,k3,k4> <reps> <rho_percent> <k_nnz> <cfg> [cfg...]
//   cfg = native[:b<B>]            read a whole key into pinned RAM, then MSM (sppark streams it to the GPU); reference path
//   cfg = tile:<lgT>:<D>[:b<B>]    key tiles read with O_DIRECT into a ring of D pinned buffers, overlapped with MSM; window from n
//   cfg = stream:<lgT>:<D>[:b<B>]  like tile, but one reader streams the tiles of all 4 keys (key j+1 prefetched while key j computes);
//                                   lgT = log2(n) emulates bellperson-style per-component double buffering
//   :b<B>  B proofs per batch: POLY per proof, then every key tile is read once and used for all B proofs
// Correctness (every run): spMVM rows vs CPU (blst), NTT chain via identity at a random coset point, MSM vs native results.
#include <algorithm>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cerrno>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <mutex>
#include <string>
#include <thread>
#include <deque>
#include <vector>
#include <fcntl.h>
#include <unistd.h>
// BEGIN-SPPARK-INCLUDES
#include <cuda.h>
#include <cuda_runtime.h>
#define limb_t blst_api_limb_t
#include <blst.h>
#undef limb_t
#include <ff/bls12-381-fp2.hpp>
#include <ec/jacobian_t.hpp>
#include <ec/xyzz_t.hpp>
typedef jacobian_t<fp_t> point_t;
typedef xyzz_t<fp_t> bucket_t;
typedef bucket_t::affine_t affine_t;
typedef jacobian_t<fp2_t> point2_t; typedef xyzz_t<fp2_t> bucket2_t; typedef bucket2_t::affine_t affine2_t;
typedef fr_t scalar_t;
#include <msm/pippenger.cuh>
#include <ntt/ntt.cuh>
static_assert(sizeof(affine_t) == sizeof(blst_p1_affine), "affine size");
static_assert(sizeof(scalar_t) == sizeof(blst_scalar), "scalar size");
static_assert(sizeof(fr_t) == sizeof(blst_fr), "fr size");
static_assert(sizeof(point_t) == sizeof(blst_p1), "point size");
typedef msm_t<bucket_t, point_t, affine_t, scalar_t> msm_type;
typedef msm_t<bucket2_t, point2_t, affine2_t, scalar_t> msm2_type;
#ifndef __CUDA_ARCH__
static_assert(sizeof(affine2_t) == sizeof(blst_p2_affine), "G2 affine size"); static_assert(sizeof(point2_t) == sizeof(blst_p2), "G2 point size");
#endif
struct NTTx : public NTT {
    static void run(fr_t* d, uint32_t lg, InputOutputOrder o, Direction dir, Type t, stream_t& s) { NTT_internal(d, lg, o, dir, t, s); }
};
// ---- device kernels (field arithmetic from sppark's fr_t)
__device__ __forceinline__ uint64_t dsplitmix(uint64_t z) {
    z += 0x9e3779b97f4a7c15ull; z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ull; z = (z ^ (z >> 27)) * 0x94d049bb133111ebull; return z ^ (z >> 31);
}
__global__ void k_gen_matrix(uint32_t* M, size_t n, int k, uint64_t seed, uint32_t colmask) {
    size_t i = blockIdx.x * (size_t)blockDim.x + threadIdx.x; if (i >= n) return;
    for (int j = 0; j < k; j++) { uint64_t h = dsplitmix(seed ^ (i * 977ull + j * 131071ull)); M[i * k + j] = ((uint32_t)h & colmask) | ((uint32_t)(h >> 60) << 28); }
}
__global__ void k_gen_witness(fr_t* w, size_t n, uint64_t seed, uint32_t rho_q16, int bin) {   // bin: non-zero entries are 1 (SHA-256-like witness)
    size_t i = blockIdx.x * (size_t)blockDim.x + threadIdx.x; if (i >= n) return;
    uint64_t h = dsplitmix(seed ^ (i * 7919ull));
    uint64_t* o = (uint64_t*)&w[i];
    if ((uint32_t)(h & 0xffff) >= rho_q16) { o[0] = o[1] = o[2] = o[3] = 0; return; }
    if (bin) { w[i] = fr_t::one(); return; }
    o[0] = dsplitmix(h + 1); o[1] = dsplitmix(h + 2); o[2] = dsplitmix(h + 3); o[3] = dsplitmix(h + 4) & 0x1fffffffffffffffull;   // < 2^253 < r
}
__global__ void k_spmv(const uint32_t* M, const fr_t* dict, const fr_t* w, fr_t* out, size_t n, int k) {
    size_t i = blockIdx.x * (size_t)blockDim.x + threadIdx.x; if (i >= n) return;
    fr_t acc; acc.zero();
    for (int j = 0; j < k; j++) { uint32_t e = M[i * k + j]; acc += dict[e >> 28] * w[e & 0x0fffffff]; }
    out[i] = acc;
}
__global__ void k_pointwise(fr_t* a, const fr_t* b, const fr_t* c, const fr_t* inv_zc, size_t n) {
    size_t i = blockIdx.x * (size_t)blockDim.x + threadIdx.x; if (i >= n) return;
    a[i] = (a[i] * b[i] - c[i]) * (*inv_zc);
}
__global__ void k_bump(fr_t* a) { a[0] += fr_t::one(); }   // negative test only
__global__ void k_check_pw(const fr_t* h, const fr_t* a, const fr_t* b, const fr_t* c, const fr_t* zc, size_t n, unsigned long long* bad) {
    size_t i = blockIdx.x * (size_t)blockDim.x + threadIdx.x; if (i >= n) return;
    fr_t l = h[i] * (*zc) + c[i]; fr_t r = a[i] * b[i]; if (!(l - r).is_zero()) atomicAdd(bad, 1ull);
}
__device__ __forceinline__ fr_t fr_pow(fr_t base, size_t e) {
    fr_t r = fr_t::one();
    while (e) { if (e & 1) r = r * base; base = base * base; e >>= 1; }
    return r;
}
__global__ void k_eval_partial(const fr_t* coef, size_t n, const fr_t* zp, fr_t* partial) {   // partial[block] = sum_{i in block} coef[i] z^i
    extern __shared__ fr_t sh[];
    size_t i = blockIdx.x * (size_t)blockDim.x + threadIdx.x;
    fr_t v; v.zero();
    if (i < n) v = coef[i] * fr_pow(*zp, i);
    sh[threadIdx.x] = v; __syncthreads();
    for (int s = 128; s > 0; s >>= 1) { if (threadIdx.x < s) sh[threadIdx.x] += sh[threadIdx.x + s]; __syncthreads(); }
    if (threadIdx.x == 0) partial[blockIdx.x] = sh[0];
}
// END-SPPARK-INCLUDES

#define CK(x) do { cudaError_t e_ = (x); if (e_ != cudaSuccess) { \
    fprintf(stderr, "CUDA error %s at %s:%d\n", cudaGetErrorString(e_), __FILE__, __LINE__); exit(2); } } while (0)

struct hdr_t { char magic[8]; uint64_t n, k, seed, point_sz, reserved[3]; };
static const size_t HDR = 4096, PT = 96, PT2 = 192;
static const int MAXB = 8, NKEYS = 4;

struct cfg_t { std::string name; int kind; int lgT; int depth; int B; bool hf = false; bool dt = false; bool warm = false; bool cb = false; bool po = false; };   // v13p3 cb: online-carousel admits only at key-component boundaries   // dt (v10): copy each tile to the device once and run every proof on the device copy   // hf: stream the H key first   // kind 0=native 1=tile
struct run_t { double total = 0, poly = 0, msm_gpu = 0, wait = 0, read = 0; std::vector<blst_p1> sums; std::vector<blst_p2> sums2; };   // sums: B*NKEYS (G1), sums2: B (G2)

static size_t N = 0; static int LGN = 0, KNNZ = 4;
static std::vector<int> FDS;                      // NKEYS fds (may repeat)
static scalar_t* D_W[MAXB]; static fr_t* D_H[MAXB]; static fr_t* EXT_H[MAXB]; static const char* EXT_DIR = nullptr; // per-proof device vectors (witness, H coefficients)
static fr_t *D_A, *D_B, *D_C;                     // POLY temporaries
static uint32_t* D_M[3]; static fr_t* D_DICT;      // R1CS matrices + value dictionary
static fr_t* D_PART;                              // eval partials
static blst_fr H_DICT[16], G_N_MINUS_1;           // host copies
static fr_t *D_INV_ZC, *D_Z;                      // device copies of constants
static const gpu_t* GPU;
static std::map<int, msm_type*> MSM_TILE;         // lgT -> msm_t sized from whole n
static msm_type* MSM_FULL = nullptr;              // points==nullptr, streams whole key from host
static std::map<int, msm2_type*> MSM2_TILE; static msm2_type* MSM2_FULL = nullptr;   // G2 contexts
static int NC = 4, FD2 = -1; static size_t N2 = 0;   // number of ring components (5 with G2), G2 key fd and points in its file
static size_t VRAM_FREE_START = 0, VRAM_FREE_MIN = (size_t)-1; static bool EVENTS = false;
static bool CORRUPT_POLY = false, CORRUPT_MSM = false; static int WBIN = 0;   // TZ_WBIN=1: binary witness
static std::vector<struct cfg_t> OCFGS;   // online (arrival-driven) configurations
static fr_t* D_ZC; static unsigned long long* D_BAD; static bool TRACE = false;   // TZ_TRACE: per-tile timeline of stream runs   // full POLY check   // negative tests (env TZ_CORRUPT_POLY / TZ_CORRUPT_MSM)

static double now_ms() { return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
static double quant(std::vector<double> v, double q) {
    std::sort(v.begin(), v.end()); double pos = q * (v.size() - 1); size_t lo = (size_t)pos, hi = std::min(lo + 1, v.size() - 1);
    return v[lo] + (pos - lo) * (v[hi] - v[lo]);
}
static uint64_t splitmix(uint64_t& st) { uint64_t z = (st += 0x9e3779b97f4a7c15ull); z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ull; z = (z ^ (z >> 27)) * 0x94d049bb133111ebull; return z ^ (z >> 31); }
static uint64_t hsplitmix(uint64_t z) { z += 0x9e3779b97f4a7c15ull; z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ull; z = (z ^ (z >> 27)) * 0x94d049bb133111ebull; return z ^ (z >> 31); }
static void read_full(int fd, char* dst, size_t bytes, off_t off) {
    size_t done = 0;
    while (done < bytes) {
        ssize_t r = pread(fd, dst + done, std::min(bytes - done, (size_t)1 << 30), off + (off_t)done);
        if (r <= 0) { fprintf(stderr, "pread failed (%zd) at off=%lld: %s\n", r, (long long)(off + (off_t)done), strerror(errno)); exit(3); }
        done += (size_t)r;
    }
}
static void add_p(blst_p1& acc, const point_t& t) { blst_p1 prev = acc; blst_p1_add_or_double(&acc, &prev, (const blst_p1*)&t); }
static void check_invoke(const RustError& e) { if (e.code != cudaSuccess) { fprintf(stderr, "invoke error %d\n", e.code); exit(4); } }
static blst_p1 zero_p() { blst_p1 z; memset(&z, 0, sizeof z); return z; }
static blst_p2 zero_p2() { blst_p2 z; memset(&z, 0, sizeof z); return z; }
static void add_p2(blst_p2& acc, const point2_t& t) { blst_p2 prev = acc; blst_p2_add_or_double(&acc, &prev, (const blst_p2*)&t); }
static void track_vram() { size_t f, t; CK(cudaMemGetInfo(&f, &t)); VRAM_FREE_MIN = std::min(VRAM_FREE_MIN, f); }
// v10: device-resident tile. Without it, every proof's invoke() passes the HOST tile and sppark copies it H2D again
// (B copies per tile). With cfg flag "dt" the tile is copied once into DTILE and all proofs read it as a device pointer.
static bool CUR_DT = false; static affine_t* DTILE = nullptr; static size_t DTILE_N = 0;
static affine_t* stage_tile(const affine_t* h, size_t tn) {
    if (DTILE_N < tn) { if (DTILE) CK(cudaFree(DTILE)); CK(cudaMalloc((void**)&DTILE, tn * PT)); DTILE_N = tn; }
    CK(cudaMemcpy(DTILE, h, tn * PT, cudaMemcpyHostToDevice)); return DTILE;
}
#define TILE_INVOKE(m, out, hbuf, dpts, tn, sc) ((dpts) ? (m)->invoke((out), dev_ptr_t<affine_t>(dpts), (tn), dev_ptr_t<scalar_t>(sc), true) \
                                                       : (m)->invoke((out), (hbuf), (tn), dev_ptr_t<scalar_t>(sc), true))
static void rand_fr(blst_fr* out, uint64_t& st) { uint64_t v[4] = {splitmix(st), splitmix(st), splitmix(st), splitmix(st) & 0x1fffffffffffffffull}; blst_scalar s; blst_scalar_from_uint64(&s, v); blst_fr_from_scalar(out, &s); }

static bool parse_cfg(const char* s, cfg_t& c) {
    std::vector<std::string> tok; std::string cur;
    for (const char* p = s;; p++) { if (*p == ':' || *p == 0) { tok.push_back(cur); cur.clear(); if (!*p) break; } else cur += *p; }
    c.name = s; c.kind = -1; c.lgT = 0; c.depth = 0; c.B = 1; size_t i = 1;
    if (tok[0] == "native") c.kind = 0;
    else if (tok[0] == "tile" && tok.size() >= 3) { c.kind = 1; c.lgT = atoi(tok[1].c_str()); c.depth = atoi(tok[2].c_str()); i = 3; if (c.depth < 1) return false; }
    else if ((tok[0] == "online-greedy" || tok[0] == "online-carousel") && tok.size() >= 3) { c.kind = tok[0] == "online-greedy" ? 3 : 4; c.lgT = atoi(tok[1].c_str()); c.depth = atoi(tok[2].c_str()); i = 3; if (c.depth < 1) return false; }
    else if (tok[0] == "stream" && tok.size() >= 3) { c.kind = 2; c.lgT = atoi(tok[1].c_str()); c.depth = atoi(tok[2].c_str()); i = 3; if (c.depth < 1) return false; }
    else return false;
    for (; i < tok.size(); i++) {
        if (tok[i].size() > 1 && tok[i][0] == 'b') { c.B = atoi(tok[i].c_str() + 1); if (c.B < 1 || c.B > MAXB) return false; }
        else if (tok[i] == "hf") c.hf = true;
        else if (tok[i] == "dt") { if (c.kind == 0) return false; c.dt = true; }
        else if (tok[i] == "w") { if (c.kind != 3) return false; c.warm = true; }   // warm static batching (online-greedy only)
        else if (tok[i] == "cb") { if (c.kind != 4 || c.po) return false; c.cb = true; }   // v13p3: join only at the first tile of a key component
        else if (tok[i] == "po") { if (c.kind != 4 || c.cb) return false; c.po = true; }   // v13p7: POLY on a second stream (TierZK-PO)
        else return false;
    }
    return true;
}

// ---- POLY phase for proof b (witness D_W[b] -> H coefficients D_H[b]); returns ms
static stream_t* POLY_ON = nullptr;   // v13p7: stream of POLY during a po configuration (nullptr: the GPU's own stream)
static bool NO_DEVSYNC = false;       // v13p7: set during a po configuration (see the header)
static bool PO_EARLY = false;         // v13p7: TZ_PO_EARLY=1, negative test only
static double poly_phase(int b, bool check, int& fails) {
    stream_t& gst = *GPU; stream_t& st = POLY_ON ? *POLY_ON : gst; cudaStream_t s = st;
    size_t grid = (N + 255) / 256;
    double a0 = now_ms();
    k_spmv<<<grid, 256, 0, s>>>(D_M[0], D_DICT, D_W[b], D_A, N, KNNZ);
    k_spmv<<<grid, 256, 0, s>>>(D_M[1], D_DICT, D_W[b], D_B, N, KNNZ);
    k_spmv<<<grid, 256, 0, s>>>(D_M[2], D_DICT, D_W[b], D_C, N, KNNZ);
    CK(cudaGetLastError());
    if (check) {                                         // spMVM rows vs CPU
        CK(cudaStreamSynchronize(s));
        std::vector<fr_t> w_rows; uint64_t rs = 777;
        for (int r = 0; r < 32; r++) {
            size_t i = splitmix(rs) % N;
            for (int m = 0; m < 3; m++) {
                blst_fr acc; memset(&acc, 0, sizeof acc);
                for (int j = 0; j < KNNZ; j++) {
                    uint64_t h = hsplitmix((uint64_t)(0xC0FFEE + m) ^ (i * 977ull + j * 131071ull));
                    uint32_t col = (uint32_t)h & (uint32_t)(N - 1); uint32_t di = (uint32_t)(h >> 60);
                    blst_fr wv; CK(cudaMemcpy(&wv, D_W[b] + col, sizeof wv, cudaMemcpyDeviceToHost));
                    blst_fr t; blst_fr_mul(&t, &H_DICT[di], &wv); blst_fr_add(&acc, &acc, &t);
                }
                blst_fr g; fr_t* src = m == 0 ? D_A : m == 1 ? D_B : D_C;
                CK(cudaMemcpy(&g, src + i, sizeof g, cudaMemcpyDeviceToHost));
                if (memcmp(&g, &acc, sizeof g) != 0) { fails++; fprintf(stderr, "spmv mismatch m=%d row=%zu\n", m, i); }
            }
        }
    }
    for (fr_t* v : {D_A, D_B, D_C}) NTTx::run(v, LGN, NTT::InputOutputOrder::NN, NTT::Direction::inverse, NTT::Type::standard, st);
    blst_fr Az, Bz, Cz, Hz, z;
    if (check) {                                         // record A(z),B(z),C(z) at z = g*omega^j (coset point) from coefficient form
        CK(cudaStreamSynchronize(s));
        uint64_t zs = 4242 + b; size_t j = splitmix(zs) % N;
        blst_fr om; memcpy(&om, &forward_roots_of_unity[LGN], sizeof om);
        blst_fr pw; memcpy(&pw, &group_gen, sizeof pw);   // z = g * om^j
        blst_fr omj; memcpy(&omj, &forward_roots_of_unity[0], sizeof omj);   // one
        for (size_t e = j, base_ = 0; e; e >>= 1, base_++) { if (e & 1) blst_fr_mul(&omj, &omj, &om); blst_fr_sqr(&om, &om); }
        blst_fr_mul(&z, &pw, &omj);
        CK(cudaMemcpy(D_Z, &z, sizeof z, cudaMemcpyHostToDevice));
        auto eval = [&](const fr_t* coef) {
            k_eval_partial<<<grid, 256, 256 * sizeof(fr_t), s>>>(coef, N, D_Z, D_PART); CK(cudaGetLastError()); CK(cudaStreamSynchronize(s));
            std::vector<blst_fr> part(grid); CK(cudaMemcpy(part.data(), D_PART, grid * sizeof(blst_fr), cudaMemcpyDeviceToHost));
            blst_fr acc; memset(&acc, 0, sizeof acc); for (auto& p : part) blst_fr_add(&acc, &acc, &p); return acc;
        };
        Az = eval(D_A); Bz = eval(D_B); Cz = eval(D_C);
    }
    for (fr_t* v : {D_A, D_B, D_C}) NTTx::run(v, LGN, NTT::InputOutputOrder::NN, NTT::Direction::forward, NTT::Type::coset, st);
    if (check) CK(cudaMemcpyAsync(D_H[b], D_A, N * sizeof(fr_t), cudaMemcpyDeviceToDevice, s));   // keep A on the coset for the full check
    k_pointwise<<<grid, 256, 0, s>>>(D_A, D_B, D_C, D_INV_ZC, N); CK(cudaGetLastError());
    if (CORRUPT_POLY) { k_bump<<<1, 1, 0, s>>>(D_A + N / 3); CK(cudaGetLastError()); }
    NTTx::run(D_A, LGN, NTT::InputOutputOrder::NN, NTT::Direction::inverse, NTT::Type::coset, st);
    if (check) {   // full check of pointwise + coset iNTT at all n points: NTT_coset(H)*(g^n-1) + C == A*B
        NTTx::run(D_A, LGN, NTT::InputOutputOrder::NN, NTT::Direction::forward, NTT::Type::coset, st);
        CK(cudaMemsetAsync(D_BAD, 0, sizeof(unsigned long long), s));
        k_check_pw<<<grid, 256, 0, s>>>(D_A, D_H[b], D_B, D_C, D_ZC, N, D_BAD); CK(cudaGetLastError());
        NTTx::run(D_A, LGN, NTT::InputOutputOrder::NN, NTT::Direction::inverse, NTT::Type::coset, st);
        unsigned long long bad = 0; CK(cudaStreamSynchronize(s)); CK(cudaMemcpy(&bad, D_BAD, sizeof bad, cudaMemcpyDeviceToHost));
        if (bad) { fails++; fprintf(stderr, "poly full-check mismatch proof=%d bad_points=%llu\n", b, bad); }
    }
    CK(cudaMemcpyAsync(D_H[b], D_A, N * sizeof(fr_t), cudaMemcpyDeviceToDevice, s));
    CK(cudaStreamSynchronize(s));
    double ms = now_ms() - a0;
    if (check) {                                         // A(z)B(z) - C(z) == H(z) * (g^n - 1) at the coset point
        k_eval_partial<<<grid, 256, 256 * sizeof(fr_t), s>>>(D_H[b], N, D_Z, D_PART); CK(cudaGetLastError()); CK(cudaStreamSynchronize(s));
        std::vector<blst_fr> part(grid); CK(cudaMemcpy(part.data(), D_PART, grid * sizeof(blst_fr), cudaMemcpyDeviceToHost));
        memset(&Hz, 0, sizeof Hz); for (auto& p : part) blst_fr_add(&Hz, &Hz, &p);
        blst_fr lhs, rhs; blst_fr_mul(&lhs, &Az, &Bz); blst_fr_sub(&lhs, &lhs, &Cz); blst_fr_mul(&rhs, &Hz, &G_N_MINUS_1);
        if (memcmp(&lhs, &rhs, sizeof lhs) != 0) { fails++; fprintf(stderr, "poly identity mismatch proof=%d\n", b); }
    }
    if (EXT_H[b]) CK(cudaMemcpy(D_H[b], EXT_H[b], N * sizeof(fr_t), cudaMemcpyDeviceToDevice));   // TZ_EXT: real H from arkworks replaces the synthetic one
    return ms;
}

// ---- MSM phase: key j (0..3) with B proofs; scalars = witness (j<3) or H (j==3); Montgomery form (mont=true)
static void print_ext(const char* tag, const std::string& cfg, int b, int j, const blst_p1& p) {   // TZ_EXT: compressed G1, hex
    unsigned char o[48]; blst_p1_compress(o, &p); printf("%s,cfg=%s,proof=%d,key=%d,g1=", tag, cfg.c_str(), b, j); for (int i = 0; i < 48; i++) printf("%02x", o[i]); printf("\n");
}
static void print_ext2(const char* tag, const std::string& cfg, int b, const blst_p2& p) {   // TZ_EXT: compressed G2 (key 4), hex
    unsigned char o[96]; blst_p2_compress(o, &p); printf("%s,cfg=%s,proof=%d,key=4,g2=", tag, cfg.c_str(), b); for (int i = 0; i < 96; i++) printf("%02x", o[i]); printf("\n");
}
// ---- v13: key components and the ring sequence. Components 0..3 are G1 (A, B1, L, H; 96-byte points), component 4 (when
// TZ_G2 is set) is B in G2 (192-byte points). A G2 tile holds tn/2 points so that every tile has the same size in bytes (tn*96)
// and fits the same ring buffers. The scalars of A, B1, L and B2 are the witness; those of H are the quotient coefficients.
// The synthetic G2 key file may hold fewer points than N (N2 | N): point i of the component is file point i mod N2, read with
// O_DIRECT, so every tile is still read from the device and the reference uses the same points.
static scalar_t* scal_for(int j, int b) { return (j < 3 || j == 4) ? D_W[b] : (scalar_t*)D_H[b]; }
static size_t tiles_of(int j, size_t tn) { return j < 4 ? N / tn : 2 * N / tn; }
static size_t tpts(int j, size_t tn) { return j < 4 ? tn : tn / 2; }
struct tl_t { int j; size_t t; };
static std::vector<tl_t> ring_seq(size_t tn, bool hf) {   // fixed cyclic order of all tiles of all components
    static const int O4[2][4] = {{0, 1, 2, 3}, {3, 0, 1, 2}}, O5[2][5] = {{0, 1, 2, 4, 3}, {3, 0, 1, 2, 4}};   // hf: H first
    std::vector<tl_t> s;
    for (int k = 0; k < NC; k++) { int j = NC == 5 ? O5[hf][k] : O4[hf][k]; for (size_t t = 0; t < tiles_of(j, tn); t++) s.push_back({j, t}); }
    return s;
}
static void read_g2(char* dst, size_t pt0, size_t np) {   // np G2 points starting at component index pt0 (wraps over the N2-point file)
    while (np) { size_t p = pt0 % N2, k = std::min(np, N2 - p); read_full(FD2, dst, k * PT2, (off_t)(HDR + p * PT2)); dst += k * PT2; pt0 += k; np -= k; }
}
static void read_tile_raw(const tl_t& x, size_t tn, char* dst) {
    if (x.j < 4) read_full(FDS[x.j], dst, tn * PT, (off_t)(HDR + x.t * tn * PT)); else read_g2(dst, x.t * (tn / 2), tn / 2);
}
// v13p2 TZ_KEYVRAM, v13p4 TZ_KEYVRAM_TILES: resident tiles of one size (KV_TN points); tile t of component j sits in device slot KV_SLOT[j][t]
static bool KEYVRAM = false; static char* KV_BASE = nullptr; static size_t KV_TN = 0;
static std::vector<long> KV_SLOT[5];   // -1: the tile is streamed from storage
static bool kv_on(size_t tn) { return KEYVRAM && KV_BASE && KV_TN == tn; }
static bool kv_res(const tl_t& x, size_t tn) { return kv_on(tn) && KV_SLOT[x.j][x.t] >= 0; }
static affine_t* kv_ptr(const tl_t& x, size_t tn) { return (affine_t*)(KV_BASE + (size_t)KV_SLOT[x.j][x.t] * tn * PT); }
static void kv_preload(int lgT, char* staging, long k, bool block) {   // k < 0: every tile (TZ_KEYVRAM=1); block: first k positions
    size_t tn = (size_t)1 << lgT; const std::vector<tl_t> S = ring_seq(tn, true); const size_t G = S.size();
    const size_t kk = (k < 0 || (size_t)k > G) ? G : (size_t)k;
    for (int j = 0; j < NC; j++) KV_SLOT[j].assign(tiles_of(j, tn), -1);
    size_t nres = 0; std::string pos;
    for (size_t g = 0; g < G; g++) if (block ? g < kk : ((g + 1) * kk) / G > (g * kk) / G) { KV_SLOT[S[g].j][S[g].t] = (long)nres++; pos += (pos.empty() ? "" : ":") + std::to_string(g); }
    double a = now_ms(); if (nres) CK(cudaMalloc((void**)&KV_BASE, nres * tn * PT));
    for (size_t g = 0; g < G; g++) { const tl_t& x = S[g]; const long sl = KV_SLOT[x.j][x.t]; if (sl < 0) continue; read_tile_raw(x, tn, staging); CK(cudaMemcpy(KV_BASE + (size_t)sl * tn * PT, staging, tn * PT, cudaMemcpyHostToDevice)); }
    CK(cudaDeviceSynchronize()); KV_TN = tn; size_t f, t2; CK(cudaMemGetInfo(&f, &t2));
    printf("# keyvram preload lgT=%d tiles=%zu of=%zu placement=%s ring_positions=%s bytes_MiB=%zu ms=%.1f vram_free_MiB=%zu\n", lgT, nres, G, block ? "block" : "even", pos.empty() ? "none" : pos.c_str(), (nres * tn * PT) >> 20, now_ms() - a, f >> 20);
}
static void read_tile(const tl_t& x, size_t tn, char* dst) { if (kv_res(x, tn)) return; read_tile_raw(x, tn, dst); }   // resident tile: nothing to read
static bool PF_STREAMED = false;   // v13p6 TZ_PREFETCH=streamed (see the header)
static msm2_type* msm2_for(int lgT) { if (!MSM2_TILE.count(lgT)) MSM2_TILE[lgT] = new msm2_type(nullptr, N); return MSM2_TILE[lgT]; }
static msm_type* msm1_for(int lgT) { if (!MSM_TILE.count(lgT)) MSM_TILE[lgT] = new msm_type(nullptr, N); return MSM_TILE[lgT]; }
// one tile for one proof: adds the tile's MSM to the proof's accumulator of component x.j
static void exec_tile(const tl_t& x, size_t tn, int lgT, affine_t* hbuf, affine_t* dp, int b, blst_p1* acc1, blst_p2& acc2, bool last_tile_of_A0) {
    size_t np = tpts(x.j, tn); scalar_t* sc = scal_for(x.j, b) + x.t * np;
    if (kv_res(x, tn)) dp = kv_ptr(x, tn);   // TZ_KEYVRAM(_TILES): points already in device memory (G1 and G2)
    if (x.j < 4) {
        point_t out; RustError e = TILE_INVOKE(msm1_for(lgT), out, hbuf, dp, np, sc);
        if (!NO_DEVSYNC) CK(cudaDeviceSynchronize()); check_invoke(e); track_vram();
        if (!(CORRUPT_MSM && last_tile_of_A0)) add_p(acc1[x.j], out);
    } else {
        point2_t out; RustError e = dp ? msm2_for(lgT)->invoke(out, dev_ptr_t<affine2_t>((affine2_t*)dp), np, dev_ptr_t<scalar_t>(sc), true)
                                       : msm2_for(lgT)->invoke(out, (const affine2_t*)hbuf, np, dev_ptr_t<scalar_t>(sc), true);
        if (!NO_DEVSYNC) CK(cudaDeviceSynchronize()); check_invoke(e); track_vram(); add_p2(acc2, out);
    }
}
static void msm_native(int j, int B, run_t& R, affine_t* buf) {   // whole component per read (G2: two halves of N/2 points = N*96 bytes)
    double a = now_ms();
    if (j < 4) {
        if (!MSM_FULL) MSM_FULL = new msm_type(nullptr, N);
        read_full(FDS[j], (char*)buf, N * PT, (off_t)HDR); R.read += now_ms() - a; R.wait += now_ms() - a;
        for (int b = 0; b < B; b++) {
            point_t out; double t = now_ms(); RustError e = MSM_FULL->invoke(out, buf, N, dev_ptr_t<scalar_t>(scal_for(j, b)), true);
            CK(cudaDeviceSynchronize()); R.msm_gpu += now_ms() - t; check_invoke(e); track_vram(); add_p(R.sums[b * NKEYS + j], out);
        }
    } else {
        if (!MSM2_FULL) MSM2_FULL = new msm2_type(nullptr, N);
        for (int h = 0; h < 2; h++) {
            a = now_ms(); read_g2((char*)buf, h * (N / 2), N / 2); R.read += now_ms() - a; R.wait += now_ms() - a;
            for (int b = 0; b < B; b++) {
                point2_t out; double t = now_ms(); RustError e = MSM2_FULL->invoke(out, (const affine2_t*)buf, N / 2, dev_ptr_t<scalar_t>(scal_for(4, b) + h * (N / 2)), true);
                CK(cudaDeviceSynchronize()); R.msm_gpu += now_ms() - t; check_invoke(e); track_vram(); add_p2(R.sums2[b], out);
            }
        }
    }
}
// tile pipeline over a sequence of tiles with D buffers; B proofs share every tile. Used per component (LightZK-style, kind 1)
// and over all components in ring order (kind 2, and every pass of the online static batch). pre: tiles already resident.
// pf (v13p6): ring positions already read by the streamed prefetch; then buffers follow the streamed ordinal (see the header)
static void msm_seq(const std::vector<tl_t>& S, int lgT, int D, int B, run_t& R, std::vector<affine_t*>& buf, size_t pre = 0, const std::vector<char>* pf = nullptr) {
    size_t tn = (size_t)1 << lgT, G = S.size(); size_t lastA = 0; for (size_t g = 0; g < G; g++) if (S[g].j == 0) lastA = g;
    std::vector<size_t> bi(G); { size_t o = 0; for (size_t g = 0; g < G; g++) bi[g] = !pf ? g % D : kv_res(S[g], tn) ? 0 : (o++) % D; }
    std::vector<double> trs(G), tre(G), tcs(G), tce(G); double t0 = now_ms();
    std::mutex mu; std::condition_variable cv; size_t filled = pre, released = 0; double read_ms = 0;
    std::thread rd([&]() {
        for (size_t g = pf ? 0 : pre; g < G; g++) {
            { std::unique_lock<std::mutex> lk(mu); cv.wait(lk, [&] { return g - released < (size_t)D; }); }
            if (pf && (*pf)[g]) { { std::lock_guard<std::mutex> lk(mu); filled = g + 1; } cv.notify_all(); continue; }   // v13p6: read before the pass
            double a = now_ms(); read_tile(S[g], tn, (char*)buf[bi[g]]); double b2 = now_ms(); trs[g] = a - t0; tre[g] = b2 - t0;
            { std::lock_guard<std::mutex> lk(mu); read_ms += b2 - a; filled = g + 1; } cv.notify_all();
        }
    });
    for (size_t g = 0; g < G; g++) {
        double a = now_ms(); { std::unique_lock<std::mutex> lk(mu); cv.wait(lk, [&] { return filled > g; }); } R.wait += now_ms() - a; tcs[g] = now_ms() - t0;
        affine_t* dp = nullptr; if (CUR_DT && S[g].j < 4) { a = now_ms(); dp = stage_tile(buf[bi[g]], tn); R.msm_gpu += now_ms() - a; }
        for (int b = 0; b < B; b++) {
            a = now_ms(); exec_tile(S[g], tn, lgT, buf[bi[g]], dp, b, &R.sums[b * NKEYS], R.sums2[b], b == 0 && g == lastA && S[g].j == 0); R.msm_gpu += now_ms() - a;
        }
        tce[g] = now_ms() - t0; { std::lock_guard<std::mutex> lk(mu); released = g + 1; } cv.notify_all();
    }
    rd.join(); R.read += read_ms;
    if (TRACE) for (size_t g = 0; g < G; g++) printf("# trace lgT=%d B=%d g=%zu key=%d rs=%.1f re=%.1f cs=%.1f ce=%.1f res=%d\n", lgT, B, g, S[g].j, trs[g], tre[g], tcs[g], tce[g], (int)kv_res(S[g], tn));
}
static run_t run_cfg(const cfg_t& c, bool check, int& fails, affine_t* natbuf, std::vector<affine_t*>& tilebuf) {
    run_t R; R.sums.assign(c.B * NKEYS, zero_p()); R.sums2.assign(c.B, zero_p2()); CUR_DT = c.dt;
    double a0 = now_ms();
    for (int b = 0; b < c.B; b++) R.poly += poly_phase(b, check, fails);
    size_t tn = (size_t)1 << c.lgT;
    if (c.kind == 2) msm_seq(ring_seq(tn, c.hf), c.lgT, c.depth, c.B, R, tilebuf);
    else for (int j = 0; j < NC; j++) {
        if (c.kind == 0) { msm_native(j, c.B, R, natbuf); continue; }
        std::vector<tl_t> S; for (size_t t = 0; t < tiles_of(j, tn); t++) S.push_back({j, t});
        msm_seq(S, c.lgT, c.depth, c.B, R, tilebuf);
    }
    R.total = now_ms() - a0; if (DTILE) { CK(cudaFree(DTILE)); DTILE = nullptr; DTILE_N = 0; }
    return R;
}
static bool proof_ok(const blst_p1* s, const blst_p2& s2, int ref_b, const std::vector<blst_p1>& REF, const std::vector<blst_p2>& REF2) {
    for (int q = 0; q < NKEYS; q++) if (!blst_p1_is_equal(&s[q], &REF[ref_b * NKEYS + q])) return false;
    return NC < 5 || blst_p2_is_equal(&s2, &REF2[ref_b]);
}

// ---- online proving: TZ_NARR Poisson arrivals at TZ_LAMBDA proofs/s (TZ_SEED). v13: TZ_NORM=1 rescales the sequence so that its
// realized rate is exactly lambda (last arrival at narr/lambda), removing the seed-to-seed variation of the offered load.
//   online-greedy   : static batch; when idle, take every arrived proof up to B, POLY each, one pass in ring order; flag w = warm
//   online-carousel : circular key scan; arrived proofs join at the next tile boundary if a slot is free and leave after one rotation
//                     (v13p3 flag cb: join only at the next key-component boundary)
static void run_online(const cfg_t& c, int& fails, std::vector<affine_t*>& buf, const std::vector<blst_p1>& REF, const std::vector<blst_p2>& REF2) {
    CUR_DT = c.dt; size_t keepv = VRAM_FREE_MIN; VRAM_FREE_MIN = (size_t)-1;
    double lam = getenv("TZ_LAMBDA") ? atof(getenv("TZ_LAMBDA")) : 0.3;
    int narr = getenv("TZ_NARR") ? atoi(getenv("TZ_NARR")) : 30;
    uint64_t seed = getenv("TZ_SEED") ? strtoull(getenv("TZ_SEED"), nullptr, 10) : 1;
    std::vector<double> arr(narr);
    double cv2 = getenv("TZ_ARRCV2") ? atof(getenv("TZ_ARRCV2")) : 1.0;
    if (cv2 > 1.0) {   // v13p5: H2 renewal arrivals (see the header)
        const double p1 = 0.5 * (1.0 + std::sqrt((cv2 - 1.0) / (cv2 + 1.0))), mu1 = 2.0 * p1 * lam, mu2 = 2.0 * (1.0 - p1) * lam;
        uint64_t st = seed; double t = 0;
        for (int i = 0; i < narr; i++) {
            double u1 = (splitmix(st) >> 11) * (1.0 / 9007199254740992.0), u2 = (splitmix(st) >> 11) * (1.0 / 9007199254740992.0);
            t += -std::log(1.0 - u2) / (u1 < p1 ? mu1 : mu2) * 1000.0; arr[i] = t;
        }
        printf("# arrivals: h2 cv2=%.3f p1=%.6f lambda=%.4f narr=%d seed=%llu\n", cv2, p1, lam, narr, (unsigned long long)seed);
    } else
    { uint64_t st = seed; double t = 0; for (int i = 0; i < narr; i++) { double u = (splitmix(st) >> 11) * (1.0 / 9007199254740992.0); t += -std::log(1.0 - u) / lam * 1000.0; arr[i] = t; } }
    bool norm = getenv("TZ_NORM") != nullptr;
    if (norm) { double sc = (narr / lam * 1000.0) / arr[narr - 1]; for (auto& x : arr) x *= sc; }
    const int SL = c.B; size_t tn = (size_t)1 << c.lgT; msm1_for(c.lgT); if (NC == 5) msm2_for(c.lgT);
    const std::vector<tl_t> S = ring_seq(tn, c.hf); const size_t G = S.size();
    std::vector<double> lat; int bad = 0, next = 0; double t0 = now_ms();
    auto now_rel = [&]() { return now_ms() - t0; };
    auto wait_until = [&](double tr) { double d = tr - now_rel(); if (d > 0) std::this_thread::sleep_for(std::chrono::microseconds((long long)(d * 1000))); };
    if (c.kind == 3) {
        const size_t PRE = std::min((size_t)c.depth, G); std::thread pf;
        std::vector<char> pfset(G, 0); std::vector<size_t> pfpos;   // v13p6: the first D streamed ring positions
        if (PF_STREAMED && c.warm) {
            for (size_t g = 0; g < G && pfpos.size() < (size_t)c.depth; g++) if (!kv_res(S[g], tn)) { pfpos.push_back(g); pfset[g] = 1; }
            std::string ps; for (size_t g : pfpos) ps += (ps.empty() ? "" : ":") + std::to_string(g);
            printf("# prefetch: streamed cfg=%s D=%d positions=%s\n", c.name.c_str(), c.depth, ps.empty() ? "none" : ps.c_str());
        }
        auto prefetch = [&]() {
            if (PF_STREAMED) { for (size_t i = 0; i < pfpos.size(); i++) read_tile(S[pfpos[i]], tn, (char*)buf[i]); }   // ordinal i < D: buffer i
            else for (size_t g = 0; g < PRE; g++) read_tile(S[g], tn, (char*)buf[g % c.depth]);
        };
        if (c.warm) pf = std::thread(prefetch);
        while (next < narr) {
            if (arr[next] > now_rel()) wait_until(arr[next]);
            int k = 0; while (next + k < narr && arr[next + k] <= now_rel() && k < SL) k++;
            double bstart = now_rel(); run_t R; R.sums.assign(k * NKEYS, zero_p()); R.sums2.assign(k, zero_p2());
            for (int b = 0; b < k; b++) R.poly += poly_phase(b, false, fails);
            if (c.warm) pf.join();
            if (PF_STREAMED && c.warm) msm_seq(S, c.lgT, c.depth, k, R, buf, 0, &pfset); else msm_seq(S, c.lgT, c.depth, k, R, buf, c.warm ? PRE : 0);
            if (c.warm) pf = std::thread(prefetch);
            double done = now_rel();
            for (int b = 0; b < k; b++) {
                if (EVENTS) printf("# ev,cfg=%s,proof=%d,slot=%d,arr_ms=%.1f,admit_ms=%.1f,join_tile=0,done_ms=%.1f,take_ms=%.1f\n", c.name.c_str(), next + b, b, arr[next + b], bstart, done, bstart);
                lat.push_back(done - arr[next + b]); if (!proof_ok(&R.sums[b * NKEYS], R.sums2[b], b, REF, REF2)) bad++;
            }
            next += k;
        }
        if (pf.joinable()) pf.join();
    } else {
        std::mutex mu; std::condition_variable cv; size_t filled = 0, released = 0; bool stop = false;
        std::thread rd([&]() {
            for (size_t g = 0;; g++) {
                { std::unique_lock<std::mutex> lk(mu); cv.wait(lk, [&] { return stop || g - released < (size_t)c.depth; }); if (stop) return; }
                read_tile(S[g % G], tn, (char*)buf[g % c.depth]);
                { std::lock_guard<std::mutex> lk(mu); filled = g + 1; } cv.notify_all();
            }
        });
        struct pf_t { int slot; double arr; size_t left; blst_p1 s[NKEYS]; blst_p2 s2; int id; double adm; size_t g0; double take; };
        std::vector<pf_t> fl; std::vector<int> freeS; for (int q = SL - 1; q >= 0; q--) freeS.push_back(q);
        if (c.po) {   // v13p7 TierZK-PO (see the header)
            static stream_t* PST = nullptr; if (!PST) PST = new stream_t(GPU->id());
            std::mutex pm; std::condition_variable pcv; std::deque<pf_t> pin; std::vector<pf_t> pdone; bool pstop = false; int pending = 0;
            POLY_ON = PST; NO_DEVSYNC = true;
            std::thread pw([&]() {
                CK(cudaSetDevice(GPU->id())); int pfails = 0;
                for (;;) {
                    pf_t q; { std::unique_lock<std::mutex> lk(pm); pcv.wait(lk, [&] { return pstop || !pin.empty(); }); if (pin.empty()) return; q = pin.front(); pin.pop_front(); }
                    CK(cudaMemsetAsync(D_H[q.slot], 0, N * sizeof(fr_t), (cudaStream_t)*PST));   // a premature join would read zeros
                    if (PO_EARLY) {   // negative test: the proof joins at once and its POLY starts 200 ms later
                        CK(cudaStreamSynchronize((cudaStream_t)*PST)); { std::lock_guard<std::mutex> lk(pm); pdone.push_back(q); } pcv.notify_all();
                        std::this_thread::sleep_for(std::chrono::milliseconds(200));
                    }
                    poly_phase(q.slot, false, pfails);
                    if (!PO_EARLY) { { std::lock_guard<std::mutex> lk(pm); pdone.push_back(q); } pcv.notify_all(); }
                }
            });
            size_t g = 0;
            while (next < narr || !fl.empty() || pending > 0) {
                while (next < narr && arr[next] <= now_rel() && !freeS.empty()) {   // admission at this tile boundary: POLY goes to the worker
                    int sl = freeS.back(); freeS.pop_back(); pf_t pf; pf.slot = sl; pf.arr = arr[next]; pf.left = G;
                    for (int q = 0; q < NKEYS; q++) pf.s[q] = zero_p(); pf.s2 = zero_p2(); pf.id = next; pf.adm = 0; pf.g0 = 0; pf.take = now_rel();
                    { std::lock_guard<std::mutex> lk(pm); pin.push_back(pf); } pcv.notify_all(); pending++; next++;
                }
                { std::lock_guard<std::mutex> lk(pm); for (auto& q : pdone) { q.adm = now_rel(); q.g0 = g % G; fl.push_back(q); pending--; } pdone.clear(); }   // POLY ended: join here
                if (fl.empty()) {   // nothing to scan: the ring waits for a POLY to end or for the next arrival
                    std::unique_lock<std::mutex> lk(pm);
                    if (!pdone.empty()) continue;
                    if (pending > 0) {
                        const double tw = (next < narr && !freeS.empty()) ? arr[next] - now_rel() : 3.6e6;
                        pcv.wait_for(lk, std::chrono::microseconds((long long)(std::max(0.0, tw) * 1000)), [&] { return !pdone.empty(); });
                    } else { lk.unlock(); if (next < narr) wait_until(arr[next]); }
                    continue;
                }
                { std::unique_lock<std::mutex> lk(mu); cv.wait(lk, [&] { return filled > g; }); }
                const tl_t& x = S[g % G];
                affine_t* dp = (CUR_DT && x.j < 4) ? stage_tile(buf[g % c.depth], tn) : nullptr;
                for (auto& pf : fl) { exec_tile(x, tn, c.lgT, buf[g % c.depth], dp, pf.slot, pf.s, pf.s2, false); pf.left--; }
                { std::lock_guard<std::mutex> lk(mu); released = g + 1; } cv.notify_all();
                double tnow = now_rel();
                for (auto it = fl.begin(); it != fl.end();) {
                    if (it->left == 0) {
                        if (EVENTS) printf("# ev,cfg=%s,proof=%d,slot=%d,arr_ms=%.1f,admit_ms=%.1f,join_tile=%zu,done_ms=%.1f,take_ms=%.1f\n", c.name.c_str(), it->id, it->slot, it->arr, it->adm, it->g0, tnow, it->take);
                        if (EXT_DIR) { for (int q = 0; q < NKEYS; q++) print_ext("ext_ring", c.name, it->slot, q, it->s[q]); if (NC == 5) print_ext2("ext_ring", c.name, it->slot, it->s2); }
                        lat.push_back(tnow - it->arr); if (!proof_ok(it->s, it->s2, it->slot, REF, REF2)) bad++;
                        freeS.push_back(it->slot); it = fl.erase(it);
                    } else ++it;
                }
                g++;
            }
            { std::lock_guard<std::mutex> lk(pm); pstop = true; } pcv.notify_all(); pw.join();
            POLY_ON = nullptr; NO_DEVSYNC = false;
        } else
        for (size_t g = 0; next < narr || !fl.empty(); g++) {
            if (fl.empty() && next < narr && arr[next] > now_rel()) wait_until(arr[next]);
            const bool bnd = !c.cb || g % G == 0 || S[g % G].j != S[(g + G - 1) % G].j;   // v13p3: admission point?
            while (bnd && next < narr && arr[next] <= now_rel() && !freeS.empty()) {
                int sl = freeS.back(); freeS.pop_back(); const double take = now_rel(); poly_phase(sl, false, fails);
                pf_t pf; pf.slot = sl; pf.arr = arr[next]; pf.left = G; for (int q = 0; q < NKEYS; q++) pf.s[q] = zero_p(); pf.s2 = zero_p2();
                pf.id = next; pf.adm = now_rel(); pf.g0 = g % G; pf.take = take; fl.push_back(pf); next++;
            }
            { std::unique_lock<std::mutex> lk(mu); cv.wait(lk, [&] { return filled > g; }); }
            const tl_t& x = S[g % G];
            affine_t* dp = (CUR_DT && !fl.empty() && x.j < 4) ? stage_tile(buf[g % c.depth], tn) : nullptr;
            for (auto& pf : fl) { exec_tile(x, tn, c.lgT, buf[g % c.depth], dp, pf.slot, pf.s, pf.s2, false); pf.left--; }
            { std::lock_guard<std::mutex> lk(mu); released = g + 1; } cv.notify_all();
            double tnow = now_rel();
            for (auto it = fl.begin(); it != fl.end();) {
                if (it->left == 0) {
                    if (EVENTS) printf("# ev,cfg=%s,proof=%d,slot=%d,arr_ms=%.1f,admit_ms=%.1f,join_tile=%zu,done_ms=%.1f,take_ms=%.1f\n", c.name.c_str(), it->id, it->slot, it->arr, it->adm, it->g0, tnow, it->take);
                    if (EXT_DIR) { for (int q = 0; q < NKEYS; q++) print_ext("ext_ring", c.name, it->slot, q, it->s[q]); if (NC == 5) print_ext2("ext_ring", c.name, it->slot, it->s2); }
                    lat.push_back(tnow - it->arr); if (!proof_ok(it->s, it->s2, it->slot, REF, REF2)) bad++;
                    freeS.push_back(it->slot); it = fl.erase(it);
                } else ++it;
            }
        }
        { std::lock_guard<std::mutex> lk(mu); stop = true; } cv.notify_all(); rd.join();
    }
    if (DTILE) { CK(cudaFree(DTILE)); DTILE = nullptr; DTILE_N = 0; }
    std::sort(lat.begin(), lat.end()); auto q = [&](double x) { return lat[(size_t)(x * (lat.size() - 1))] / 1000.0; };
    double mean = 0; for (double v : lat) mean += v; mean /= lat.size() * 1000.0;
    printf("tierzk_online,n=2^%d,g2=%d,cfg=%s,lambda=%.3f,norm=%d,narr=%d,seed=%llu,thru_per_s=%.4f,p50_s=%.3f,mean_s=%.3f,p90_s=%.3f,p99_s=%.3f,max_s=%.3f,msm_mismatch=%d,vram_cfg_MiB=%zu\n",
           LGN, NC == 5, c.name.c_str(), lam, (int)norm, narr, (unsigned long long)seed, lat.size() / now_rel() * 1000.0, q(.5), mean, q(.9), q(.99), q(1.0), bad, VRAM_FREE_MIN == (size_t)-1 ? (size_t)0 : (VRAM_FREE_START - VRAM_FREE_MIN) >> 20);
    VRAM_FREE_MIN = std::min(keepv, VRAM_FREE_MIN);
    fflush(stdout); fails += bad;
}

int main(int argc, char** argv) {
    setvbuf(stdout, nullptr, _IOLBF, 0);   // line-buffered: keep output if the process dies
    if (argc < 6) { fprintf(stderr, "usage: %s <key.bin|k1,k2,k3,k4> <reps> <rho_percent> <k_nnz> <cfg> [cfg...]\n", argv[0]); return 1; }
    std::vector<std::string> keys; { std::string cur; for (const char* p = argv[1];; p++) { if (*p == ',' || !*p) { keys.push_back(cur); cur.clear(); if (!*p) break; } else cur += *p; } }
    if (keys.size() != 1 && keys.size() != 4) { fprintf(stderr, "need 1 or 4 key files\n"); return 1; }
    int reps = atoi(argv[2]); int rho = atoi(argv[3]); KNNZ = atoi(argv[4]);
    CORRUPT_POLY = getenv("TZ_CORRUPT_POLY") != nullptr; CORRUPT_MSM = getenv("TZ_CORRUPT_MSM") != nullptr; TRACE = getenv("TZ_TRACE") != nullptr; WBIN = getenv("TZ_WBIN") != nullptr; EVENTS = getenv("TZ_EVENTS") != nullptr;
    if (WBIN) printf("# witness: binary (non-zero entries = 1), rho=%d%% non-zero\n", rho);
    if (CORRUPT_POLY || CORRUPT_MSM) printf("# NEGATIVE TEST corrupt_poly=%d corrupt_msm=%d (failures expected)\n", (int)CORRUPT_POLY, (int)CORRUPT_MSM);
    if (rho < 0 || rho > 100 || KNNZ < 1 || KNNZ > 64) { fprintf(stderr, "bad rho/k\n"); return 1; }
    std::vector<cfg_t> cfgs; int maxb = 1, maxlgT = 0, maxD = 1; bool need_native = true;
    for (int i = 5; i < argc; i++) { cfg_t c; if (!parse_cfg(argv[i], c)) { fprintf(stderr, "bad cfg '%s'\n", argv[i]); return 1; } maxb = std::max(maxb, c.B); if (c.kind >= 1) { maxlgT = std::max(maxlgT, c.lgT); maxD = std::max(maxD, c.depth); } if (c.kind >= 3) OCFGS.push_back(c); else cfgs.push_back(c); }
    for (int j = 0; j < NKEYS; j++) {
        int fd = open(keys[keys.size() == 1 ? 0 : j].c_str(), O_RDONLY | (getenv("TZ_NODIRECT") ? 0 : O_DIRECT)); if (fd < 0) { perror("open key"); return 1; } FDS.push_back(fd);
        void* hb; if (posix_memalign(&hb, 4096, HDR)) return 1; read_full(fd, (char*)hb, HDR, 0); hdr_t h; memcpy(&h, hb, sizeof h); free(hb);
        if (memcmp(h.magic, "TZKBASE2", 8) != 0 || h.point_sz != PT) { fprintf(stderr, "bad header %s\n", keys[keys.size() == 1 ? 0 : j].c_str()); return 1; }
        if (j == 0) N = h.n; else if (h.n != N) { fprintf(stderr, "key sizes differ\n"); return 1; }
    }
    if (const char* g2 = getenv("TZ_G2")) {   // v13: B in G2 as the fifth ring component
        FD2 = open(g2, O_RDONLY | (getenv("TZ_NODIRECT") ? 0 : O_DIRECT)); if (FD2 < 0) { perror("open TZ_G2"); return 1; }
        void* hb; if (posix_memalign(&hb, 4096, HDR)) return 1; read_full(FD2, (char*)hb, HDR, 0); hdr_t h; memcpy(&h, hb, sizeof h); free(hb);
        if (memcmp(h.magic, "TZKBASE2", 8) != 0 || h.point_sz != PT2) { fprintf(stderr, "bad G2 header %s\n", g2); return 1; }
        N2 = h.n; if (N2 < 1024 || (N2 & (N2 - 1))) { fprintf(stderr, "G2 file must hold a power of two >= 1024 points\n"); return 1; }
        NC = 5;
    }
    while (((size_t)1 << LGN) < N) LGN++;
    if (((size_t)1 << LGN) != N || LGN > 27) { fprintf(stderr, "n must be a power of two <= 2^27\n"); return 1; }
    for (auto& c : cfgs) if (c.kind >= 1 && (c.lgT < 10 || c.lgT > LGN)) { fprintf(stderr, "lgT out of range\n"); return 1; }

    GPU = &select_gpu(0); cudaStream_t s = *GPU;
    cudaDeviceProp prop; CK(cudaGetDeviceProperties(&prop, 0));
    size_t vf, vt; CK(cudaMemGetInfo(&vf, &vt)); VRAM_FREE_START = vf;
    printf("# tierzk_groth16 gpu=%s n=2^%d keys=%zu g2=%d g2_file_points=%zu reps=%d rho=%d%% k=%d max_B=%d\n", prop.name, LGN, keys.size(), NC == 5, N2, reps, rho, KNNZ, maxb);

    // ---- synthetic instance on the GPU
    uint64_t hs = 99;
    for (int i = 0; i < 16; i++) rand_fr(&H_DICT[i], hs);
    CK(cudaMalloc(&D_DICT, 16 * sizeof(fr_t))); CK(cudaMemcpy(D_DICT, H_DICT, 16 * sizeof(fr_t), cudaMemcpyHostToDevice));
    size_t grid = (N + 255) / 256;
    for (int m = 0; m < 3; m++) { CK(cudaMalloc(&D_M[m], N * KNNZ * sizeof(uint32_t))); k_gen_matrix<<<grid, 256, 0, s>>>(D_M[m], N, KNNZ, 0xC0FFEE + m, (uint32_t)(N - 1)); }
    for (int b = 0; b < maxb; b++) {
        CK(cudaMalloc(&D_W[b], N * sizeof(fr_t))); CK(cudaMalloc(&D_H[b], N * sizeof(fr_t)));
        k_gen_witness<<<grid, 256, 0, s>>>(D_W[b], N, 31337 + 1000ull * b, (uint32_t)(rho * 65536 / 100), WBIN);
    }
    EXT_DIR = getenv("TZ_EXT");
    if (EXT_DIR) {   // validation mode: witness (scalars of keys A, B1, L) and H coefficients of proof b from <dir>/w<b>.bin, <dir>/h<b>.bin
        CK(cudaStreamSynchronize(s)); std::vector<char> hb(N * sizeof(fr_t));
        for (int b = 0; b < maxb; b++) for (int which = 0; which < 2; which++) {
            std::string f = std::string(EXT_DIR) + (which ? "/h" : "/w") + std::to_string(b) + ".bin"; FILE* fp = fopen(f.c_str(), "rb");
            if (!fp || fread(hb.data(), 1, hb.size(), fp) != hb.size()) { fprintf(stderr, "TZ_EXT: cannot read %s (need %zu bytes)\n", f.c_str(), hb.size()); return 6; } fclose(fp);
            if (which) { CK(cudaMalloc(&EXT_H[b], N * sizeof(fr_t))); CK(cudaMemcpy(EXT_H[b], hb.data(), hb.size(), cudaMemcpyHostToDevice)); }
            else CK(cudaMemcpy(D_W[b], hb.data(), hb.size(), cudaMemcpyHostToDevice));
        }
        printf("# TZ_EXT: external witness/H loaded from %s for %d proofs\n", EXT_DIR, maxb);
    }
    CK(cudaMalloc(&D_A, N * sizeof(fr_t))); CK(cudaMalloc(&D_B, N * sizeof(fr_t))); CK(cudaMalloc(&D_C, N * sizeof(fr_t))); CK(cudaMalloc(&D_PART, grid * sizeof(fr_t)));
    CK(cudaGetLastError()); CK(cudaStreamSynchronize(s));
    {   // Z_H on the coset g*H is the constant g^n - 1
        blst_fr g; memcpy(&g, &group_gen, sizeof g); blst_fr gn = g; for (int i = 0; i < LGN; i++) blst_fr_sqr(&gn, &gn);
        blst_fr one; memcpy(&one, &forward_roots_of_unity[0], sizeof one); blst_fr_sub(&G_N_MINUS_1, &gn, &one);
        blst_fr inv; blst_fr_inverse(&inv, &G_N_MINUS_1);
        CK(cudaMalloc(&D_INV_ZC, sizeof(fr_t))); CK(cudaMalloc(&D_Z, sizeof(fr_t))); CK(cudaMemcpy(D_INV_ZC, &inv, sizeof inv, cudaMemcpyHostToDevice));
        CK(cudaMalloc(&D_ZC, sizeof(fr_t))); CK(cudaMemcpy(D_ZC, &G_N_MINUS_1, sizeof G_N_MINUS_1, cudaMemcpyHostToDevice)); CK(cudaMalloc(&D_BAD, sizeof(unsigned long long)));
    }
    // ---- MSM contexts and pinned buffers
    MSM_FULL = new msm_type(nullptr, N);
    for (auto& c : cfgs) if (c.kind >= 1) { msm1_for(c.lgT); if (NC == 5) msm2_for(c.lgT); }
    affine_t* natbuf = nullptr; if (need_native) CK(cudaMallocHost((void**)&natbuf, N * PT));
    std::vector<affine_t*> tilebuf(maxD, nullptr);
    if (maxlgT) { tilebuf[0] = natbuf;   // runs are sequential: buffer 0 shared with the native buffer (saves N*96 B of pinned RAM)
        for (int i = 1; i < maxD; i++) { CK(cudaMallocHost((void**)&tilebuf[i], ((size_t)1 << maxlgT) * PT)); if ((uintptr_t)tilebuf[i] & 4095) { fprintf(stderr, "unaligned pinned\n"); return 5; } } }
    CK(cudaMemGetInfo(&vf, &vt));
    printf("# vram_used_after_setup_MiB=%zu (matrices %zu MiB, per-proof vectors %zu MiB x %d, temps %zu MiB)\n",
           (VRAM_FREE_START - vf) >> 20, (3 * N * KNNZ * 4) >> 20, (2 * N * 32) >> 20, maxb, (3 * N * 32) >> 20);

    // ---- reference: native path with maxb proofs (checks POLY too)
    int fails = 0;
    cfg_t refc; refc.name = "native"; refc.kind = 0; refc.lgT = 0; refc.depth = 0; refc.B = maxb;
    run_t REFR = run_cfg(refc, true, fails, natbuf, tilebuf);
    printf("# reference native B=%d total_ms=%.1f poly_ms=%.1f msm_gpu_ms=%.1f read_ms=%.1f checks_failed=%d\n", maxb, REFR.total, REFR.poly, REFR.msm_gpu, REFR.read, fails);
    std::vector<blst_p1> REF = REFR.sums; std::vector<blst_p2> REF2 = REFR.sums2;
    if (getenv("TZ_FREE_REF")) { if (MSM_FULL) { delete MSM_FULL; MSM_FULL = nullptr; } if (MSM2_FULL) { delete MSM2_FULL; MSM2_FULL = nullptr; } CK(cudaDeviceSynchronize()); printf("# TZ_FREE_REF: native reference MSM contexts freed\n"); }
    KEYVRAM = getenv("TZ_KEYVRAM") != nullptr || getenv("TZ_KEYVRAM_TILES") != nullptr;
    PF_STREAMED = getenv("TZ_PREFETCH") && strcmp(getenv("TZ_PREFETCH"), "streamed") == 0;   // v13p6
    PO_EARLY = getenv("TZ_PO_EARLY") != nullptr; if (PO_EARLY) printf("# NEGATIVE TEST po_early=1 (TierZK-PO proofs join before POLY: failures expected)\n");   // v13p7
    if (PF_STREAMED) printf("# v13p6 TZ_PREFETCH=streamed: static batching prefetches the first D streamed tiles of the next pass\n");
    if (KEYVRAM) { if (!maxlgT) { fprintf(stderr, "TZ_KEYVRAM needs a tiled cfg\n"); return 1; }
        const char* kt = getenv("TZ_KEYVRAM_TILES"); const bool blk = kt && strncmp(kt, "block:", 6) == 0;
        const long kres = kt ? atol(blk ? kt + 6 : kt) : -1; kv_preload(maxlgT, (char*)tilebuf[0], kres, blk); }
    if (EXT_DIR) for (int b = 0; b < maxb; b++) { for (int j = 0; j < NKEYS; j++) print_ext("ext_ref", "native", b, j, REF[b * NKEYS + j]); if (NC == 5) print_ext2("ext_ref", "native", b, REF2[b]); }
    auto all_eq = [&](const run_t& R) { for (size_t i = 0; i < R.sums.size(); i++) if (!blst_p1_is_equal(&R.sums[i], &REF[i])) return false;
        if (NC == 5) for (size_t b = 0; b < R.sums2.size(); b++) if (!blst_p2_is_equal(&R.sums2[b], &REF2[b])) return false; return true; };

    for (auto& c : cfgs) { run_t R = run_cfg(c, true, fails, natbuf, tilebuf); bool ok = all_eq(R); if (!ok) fails++;
        printf("# warmup cfg=%s total_ms=%.1f poly_ms=%.1f msm_gpu_ms=%.1f wait_ms=%.1f read_ms=%.1f correct=%s\n", c.name.c_str(), R.total, R.poly, R.msm_gpu, R.wait, R.read, ok ? "OK" : "MISMATCH"); }
    std::vector<std::vector<run_t>> res(cfgs.size()); std::vector<size_t> cfgmin(cfgs.size(), (size_t)-1);
    for (int r = 0; r < reps; r++)
        for (size_t ci = 0; ci < cfgs.size(); ci++) { size_t keep = VRAM_FREE_MIN; VRAM_FREE_MIN = (size_t)-1; run_t R = run_cfg(cfgs[ci], false, fails, natbuf, tilebuf); cfgmin[ci] = std::min(cfgmin[ci], VRAM_FREE_MIN); VRAM_FREE_MIN = std::min(keep, VRAM_FREE_MIN); if (!all_eq(R)) fails++; res[ci].push_back(R); }
    for (size_t ci = 0; ci < cfgs.size(); ci++) {
        std::vector<double> tot, pol, mg, wt, rd, pp, ratio; double B = cfgs[ci].B, B0 = cfgs[0].B;
        for (int r = 0; r < reps; r++) { auto& R = res[ci][r]; tot.push_back(R.total); pol.push_back(R.poly); mg.push_back(R.msm_gpu); wt.push_back(R.wait); rd.push_back(R.read); pp.push_back(R.total / B); ratio.push_back((R.total / B) / (res[0][r].total / B0)); }
        printf("tierzk_groth16,bls12-381,n=2^%d,g2=%d,rho=%d,k=%d,cfg=%s,reps=%d,total_med_ms=%.2f,q1=%.2f,q3=%.2f,poly_med_ms=%.2f,msm_gpu_med_ms=%.2f,wait_med_ms=%.2f,read_med_ms=%.2f,per_proof_med_ms=%.2f,ratio_to_%s_med=%.3f,ratio_q1=%.3f,ratio_q3=%.3f,vram_peak_MiB=%zu,vram_cfg_MiB=%zu,fails=%d\n",
               LGN, (int)(NC == 5), rho, KNNZ, cfgs[ci].name.c_str(), reps, quant(tot, .5), quant(tot, .25), quant(tot, .75), quant(pol, .5), quant(mg, .5), quant(wt, .5), quant(rd, .5), quant(pp, .5),
               cfgs[0].name.c_str(), quant(ratio, .5), quant(ratio, .25), quant(ratio, .75), (VRAM_FREE_START - VRAM_FREE_MIN) >> 20, cfgmin[ci] == (size_t)-1 ? (size_t)0 : (VRAM_FREE_START - cfgmin[ci]) >> 20, fails);
    }
    for (auto& c : OCFGS) run_online(c, fails, tilebuf, REF, REF2);
    return fails ? 6 : 0;
}
