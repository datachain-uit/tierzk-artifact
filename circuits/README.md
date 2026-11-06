# Real circuits (circom 2, BLS12-381)

| Circuit | File | Constraints | Wires | Public | Domain |
|---|---|---|---|---|---|
| SHA-256 of 128 bytes (circomlib `Sha256(1024)`) | `sha1k.circom` | 93 792 | 93 881 | 256 | 2^17 |
| Merkle membership, 8 proofs of depth 20 (circomlib Poseidon and Mux1) | `merkle.circom` | 83 200 | 83 369 | 8 | 2^17 |

The circomlib Poseidon constants are defined for BN254. Compiled for BLS12-381, the Merkle circuit keeps its structure, but it is not a standard Poseidon instance. It is used only to check correctness.

## Reproduce

Tool versions are in `package-lock.json`. Witnesses are computed with the `generate_witness.js` that circom emits.

```bash
npm ci
# make circomlib reachable as ./circomlib (e.g. ln -s node_modules/circomlib circomlib)
npx circom2 sha1k.circom  --r1cs --wasm --prime bls12381
npx circom2 merkle.circom --r1cs --wasm --prime bls12381
for i in 0 1 2; do node sha1k_js/generate_witness.js sha1k_js/sha1k.wasm sha1k_in$i.json sha1k$i.wtns; done
node merkle_js/generate_witness.js merkle_js/merkle.wasm merkle_in.json  merkle.wtns
node merkle_js/generate_witness.js merkle_js/merkle.wasm merkle_in1.json merkle1.wtns
node merkle_js/generate_witness.js merkle_js/merkle.wasm merkle_in2.json merkle2.wtns
../tools/zkreal/target/release/zkreal export sha1k.r1cs  out_sha    sha1k0.wtns sha1k1.wtns sha1k2.wtns
../tools/zkreal/target/release/zkreal export merkle.r1cs out_merkle merkle.wtns merkle1.wtns merkle2.wtns
```

In `results/zkreal_assemble_cfinalA.log` the Merkle export directory is named `out_merkle2`.

The commands above are reconstructed from the files; the original shell history was not kept. `GENERATED_MD5SUMS` lists the r1cs and wtns files actually used, so a rebuild can be checked against them. `r1cs_stats.py` prints the matrix and witness statistics used to choose the synthetic witness workloads.
