# zkreal — real-circuit export and proof verification (Rust, arkworks 0.5 + blst)

Used for the real-circuit validation in Section V-B of the paper.

- `zkreal export <r1cs> <outdir> <wtns0> [wtns1 ...]`
  - runs an arkworks Groth16 setup for the circuit, with the fixed seed 20261031;
  - for each witness, computes the QAP quotient h and a reference proof, and verifies that proof;
  - writes the TierZK inputs: `keyA/keyB1/keyB2/keyL/keyH.bin` (TZKBASE2 header, blst affine points, n = 2^17), `w<b>.bin` and `h<b>.bin`, plus the reference proofs and `meta.txt`.
- `zkreal assemble <outdir> <tierzk_output.txt>`
  - reads the five MSM results per proof that TierZK prints in validation mode (`TZ_EXT=<outdir>`): four G1 results plus the G2 result computed in the scan;
  - completes each proof with arkworks (r and s terms, query[0] terms);
  - verifies it with a pairing check and compares it byte for byte with the reference proof;
  - checks that a proof whose H result is perturbed by one generator is rejected.

Build: `cargo build --release` (Rust 2024 edition; exact dependency versions in `Cargo.lock`).

`EXPORTED_*_MD5SUMS` hold the checksums of the exported keys that were used on the GPU server.
