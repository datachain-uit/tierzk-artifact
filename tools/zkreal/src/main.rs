//! zkreal — end-to-end validity check for TierZK on real circom circuits (BLS12-381, arkworks Groth16).
//!
//! export <r1cs> <outdir> <wtns0> [wtns1 ...]
//!     arkworks Groth16 setup (fixed seed) for the circuit; for each witness: QAP witness map (h), reference proof
//!     (verified). Writes TierZK inputs: keyA/keyB1/keyL/keyH.bin and keyB2.bin (G2) (TZKBASE2 header + N blst affine points, zero-padded),
//!     w<b>.bin / h<b>.bin (N blst_fr, Montgomery), plus pk.bin, rs<b>.bin, ref<b>.bin, pub<b>.bin, meta.txt.
//!     Scalars of keys A, B1, L share one vector w[k] = full[k+1]; the L key is placed at the same indices
//!     (identity at public-input positions), so TierZK's "one witness vector for A, B1, L" layout is exact.
//! assemble <outdir> <tierzk_output.txt>
//!     reads the five MSM results per proof printed by TierZK (four G1 and the G2 result; lines "ext_ref,..." and
//!     "ext_ring,..."), completes the proof with arkworks (r, s terms, query[0] terms), verifies it, compares it with the reference
//!     proof, and runs a negative test (one corrupted MSM result must be rejected).

use ark_bls12_381::{Bls12_381, Fr, G1Affine, G1Projective, G2Affine};
use ark_ec::{pairing::Pairing, AffineRepr, CurveGroup, VariableBaseMSM};
use ark_ff::{BigInteger, Field, PrimeField, Zero};
use ark_groth16::{r1cs_to_qap::{LibsnarkReduction, R1CSToQAP}, Groth16, Proof, ProvingKey};
use ark_poly::GeneralEvaluationDomain;
use ark_relations::lc;
use ark_relations::r1cs::{ConstraintMatrices, ConstraintSynthesizer, ConstraintSystemRef, LinearCombination, SynthesisError, Variable};
use ark_serialize::{CanonicalDeserialize, CanonicalSerialize};
use ark_std::UniformRand;
use rand_chacha::{rand_core::SeedableRng, ChaCha20Rng};
use std::collections::HashMap;
use std::fs;
use std::io::Write;

type E = Bls12_381;
type Lc = Vec<(u32, Fr)>;

struct R1cs { n_wires: usize, n_pub_out: usize, n_pub_in: usize, cons: Vec<(Lc, Lc, Lc)>, prime: Vec<u8> }

fn u32le(b: &[u8], p: &mut usize) -> u32 { let v = u32::from_le_bytes(b[*p..*p + 4].try_into().unwrap()); *p += 4; v }
fn u64le(b: &[u8], p: &mut usize) -> u64 { let v = u64::from_le_bytes(b[*p..*p + 8].try_into().unwrap()); *p += 8; v }

fn fr_modulus_le() -> Vec<u8> { Fr::MODULUS.to_bytes_le() }

fn read_r1cs(path: &str) -> R1cs {
    let b = fs::read(path).expect("read r1cs");
    assert_eq!(&b[0..4], b"r1cs", "not an r1cs file");
    let mut p = 8; let ns = u32le(&b, &mut p);
    let mut secs = HashMap::new();
    for _ in 0..ns { let t = u32le(&b, &mut p); let sz = u64le(&b, &mut p) as usize; secs.insert(t, (p, sz)); p += sz; }
    let (mut h, _) = secs[&1];
    let n8 = u32le(&b, &mut h) as usize; let prime = b[h..h + n8].to_vec(); h += n8;
    let n_wires = u32le(&b, &mut h) as usize; let n_pub_out = u32le(&b, &mut h) as usize; let n_pub_in = u32le(&b, &mut h) as usize;
    let _n_prv = u32le(&b, &mut h); let _n_lab = u64le(&b, &mut h); let m = u32le(&b, &mut h) as usize;
    assert_eq!(n8, 32); assert_eq!(prime, fr_modulus_le(), "r1cs prime is not the BLS12-381 scalar field (compile with --prime bls12381)");
    let (mut c, _) = secs[&2];
    let mut lc = |c: &mut usize| -> Lc { let k = u32le(&b, c); (0..k).map(|_| { let w = u32le(&b, c); let v = Fr::from_le_bytes_mod_order(&b[*c..*c + 32]); *c += 32; (w, v) }).collect() };
    let mut cons = Vec::with_capacity(m);
    for _ in 0..m { let a = lc(&mut c); let bb = lc(&mut c); let cc = lc(&mut c); cons.push((a, bb, cc)); }
    R1cs { n_wires, n_pub_out, n_pub_in, cons, prime }
}

fn read_wtns(path: &str, n_wires: usize) -> Vec<Fr> {
    let b = fs::read(path).expect("read wtns");
    assert_eq!(&b[0..4], b"wtns", "not a wtns file");
    let mut p = 8; let ns = u32le(&b, &mut p);
    let mut secs = HashMap::new();
    for _ in 0..ns { let t = u32le(&b, &mut p); let sz = u64le(&b, &mut p) as usize; secs.insert(t, (p, sz)); p += sz; }
    let (mut h, _) = secs[&1]; let n8 = u32le(&b, &mut h) as usize; assert_eq!(n8, 32);
    assert_eq!(b[h..h + 32].to_vec(), fr_modulus_le(), "wtns prime mismatch"); h += 32; let n = u32le(&b, &mut h) as usize;
    assert_eq!(n, n_wires, "wtns length != r1cs wires");
    let (d, _) = secs[&2];
    (0..n).map(|i| Fr::from_le_bytes_mod_order(&b[d + 32 * i..d + 32 * i + 32])).collect()
}

fn eval(lc: &Lc, w: &[Fr]) -> Fr { lc.iter().fold(Fr::zero(), |acc, (i, v)| acc + *v * w[*i as usize]) }

struct Circ<'a> { r: &'a R1cs, w: Option<&'a [Fr]> }
impl<'a> ConstraintSynthesizer<Fr> for Circ<'a> {
    fn generate_constraints(self, cs: ConstraintSystemRef<Fr>) -> Result<(), SynthesisError> {
        let npub = self.r.n_pub_out + self.r.n_pub_in;
        let val = |i: usize| -> Result<Fr, SynthesisError> { self.w.map(|w| w[i]).ok_or(SynthesisError::AssignmentMissing) };
        let mut vars = vec![Variable::One];
        for i in 1..=npub { vars.push(cs.new_input_variable(|| val(i))?); }
        for i in npub + 1..self.r.n_wires { vars.push(cs.new_witness_variable(|| val(i))?); }
        let to_lc = |l: &Lc| -> LinearCombination<Fr> { l.iter().fold(lc!(), |acc, (i, v)| acc + (*v, vars[*i as usize])) };
        for (a, b, c) in &self.r.cons { cs.enforce_constraint(to_lc(a), to_lc(b), to_lc(c))?; }
        Ok(())
    }
}

fn matrices(r: &R1cs) -> ConstraintMatrices<Fr> {
    let npub = r.n_pub_out + r.n_pub_in;
    let conv = |l: &Lc| -> Vec<(Fr, usize)> { l.iter().map(|(i, v)| (*v, *i as usize)).collect() };
    let a: Vec<_> = r.cons.iter().map(|c| conv(&c.0)).collect();
    let b: Vec<_> = r.cons.iter().map(|c| conv(&c.1)).collect();
    let c: Vec<_> = r.cons.iter().map(|c| conv(&c.2)).collect();
    ConstraintMatrices {
        num_instance_variables: npub + 1, num_witness_variables: r.n_wires - npub - 1, num_constraints: r.cons.len(),
        a_num_non_zero: a.iter().map(|x| x.len()).sum(), b_num_non_zero: b.iter().map(|x| x.len()).sum(), c_num_non_zero: c.iter().map(|x| x.len()).sum(),
        a, b, c,
    }
}

// ---- conversions to the blst in-memory layouts used by TierZK (sppark affine_t / fr_t, Montgomery form)
fn g1_to_blst_raw(p: &G1Affine) -> [u8; 96] {
    if p.is_zero() { return [0u8; 96]; }
    let mut comp = Vec::new(); p.serialize_compressed(&mut comp).unwrap();
    let mut aff = blst::blst_p1_affine::default();
    let rc = unsafe { blst::blst_p1_uncompress(&mut aff, comp.as_ptr()) };
    assert_eq!(rc, blst::BLST_ERROR::BLST_SUCCESS, "blst uncompress failed (encoding mismatch?)");
    let mut back = [0u8; 48]; unsafe { blst::blst_p1_affine_compress(back.as_mut_ptr(), &aff) };
    assert_eq!(&back[..], &comp[..], "ark/blst compressed encodings differ");
    unsafe { std::mem::transmute::<blst::blst_p1_affine, [u8; 96]>(aff) }
}
fn g2_to_blst_raw(p: &G2Affine) -> [u8; 192] {
    if p.is_zero() { return [0u8; 192]; }
    let mut comp = Vec::new(); p.serialize_compressed(&mut comp).unwrap();
    let mut aff = blst::blst_p2_affine::default();
    let rc = unsafe { blst::blst_p2_uncompress(&mut aff, comp.as_ptr()) };
    assert_eq!(rc, blst::BLST_ERROR::BLST_SUCCESS, "blst G2 uncompress failed");
    let mut back = [0u8; 96]; unsafe { blst::blst_p2_affine_compress(back.as_mut_ptr(), &aff) };
    assert_eq!(&back[..], &comp[..], "ark/blst G2 encodings differ");
    unsafe { std::mem::transmute::<blst::blst_p2_affine, [u8; 192]>(aff) }
}
fn write_key_g2(path: &str, n: usize, pts: &dyn Fn(usize) -> G2Affine) {
    let mut f = fs::File::create(path).unwrap();
    let mut hdr = vec![0u8; 4096];
    hdr[0..8].copy_from_slice(b"TZKBASE2"); hdr[8..16].copy_from_slice(&(n as u64).to_le_bytes()); hdr[32..40].copy_from_slice(&192u64.to_le_bytes());
    f.write_all(&hdr).unwrap();
    let mut buf = Vec::with_capacity(n * 192);
    for k in 0..n { buf.extend_from_slice(&g2_to_blst_raw(&pts(k))); }
    f.write_all(&buf).unwrap();
}
fn fr_to_blst_raw(x: &Fr) -> [u8; 32] {
    let le = x.into_bigint().to_bytes_le();
    let mut sc = blst::blst_scalar::default(); let mut f = blst::blst_fr::default();
    unsafe { blst::blst_scalar_from_lendian(&mut sc, le.as_ptr()); blst::blst_fr_from_scalar(&mut f, &sc); std::mem::transmute::<blst::blst_fr, [u8; 32]>(f) }
}

fn write_key(path: &str, n: usize, pts: &dyn Fn(usize) -> G1Affine) {
    let mut f = fs::File::create(path).unwrap();
    let mut hdr = vec![0u8; 4096];
    hdr[0..8].copy_from_slice(b"TZKBASE2"); hdr[8..16].copy_from_slice(&(n as u64).to_le_bytes());
    hdr[16..24].copy_from_slice(&0u64.to_le_bytes()); hdr[24..32].copy_from_slice(&0u64.to_le_bytes()); hdr[32..40].copy_from_slice(&96u64.to_le_bytes());
    f.write_all(&hdr).unwrap();
    let mut buf = Vec::with_capacity(n * 96);
    for k in 0..n { buf.extend_from_slice(&g1_to_blst_raw(&pts(k))); }
    f.write_all(&buf).unwrap();
}
fn write_scalars(path: &str, n: usize, v: &dyn Fn(usize) -> Fr) {
    let mut buf = Vec::with_capacity(n * 32);
    for k in 0..n { buf.extend_from_slice(&fr_to_blst_raw(&v(k))); }
    fs::write(path, buf).unwrap();
}
fn save<T: CanonicalSerialize>(path: &str, x: &T) { let mut v = Vec::new(); x.serialize_uncompressed(&mut v).unwrap(); fs::write(path, v).unwrap(); }
fn load<T: CanonicalDeserialize>(path: &str) -> T { T::deserialize_uncompressed_unchecked(&fs::read(path).unwrap()[..]).unwrap() }

fn export(args: &[String]) {
    let (r1cs_p, out) = (&args[0], &args[1]); fs::create_dir_all(out).unwrap();
    let r = read_r1cs(r1cs_p); let npub = r.n_pub_out + r.n_pub_in; let ninp = npub + 1;
    println!("r1cs: wires={} constraints={} public={} (prime {} bytes)", r.n_wires, r.cons.len(), npub, r.prime.len());
    let ws: Vec<Vec<Fr>> = args[2..].iter().map(|p| read_wtns(p, r.n_wires)).collect();
    for (b, w) in ws.iter().enumerate() {
        assert_eq!(w[0], Fr::ONE, "wire 0 must be 1");
        let bad = r.cons.iter().filter(|(a, bb, c)| eval(a, w) * eval(bb, w) != eval(c, w)).count();
        println!("witness {}: unsatisfied constraints = {}", b, bad); assert_eq!(bad, 0);
    }
    let mut rng = ChaCha20Rng::seed_from_u64(20261031);
    let pk: ProvingKey<E> = Groth16::<E, LibsnarkReduction>::generate_random_parameters_with_reduction(Circ { r: &r, w: Some(&ws[0]) }, &mut rng).unwrap();
    let mat = matrices(&r);
    let m1 = r.n_wires - 1; let hq = pk.h_query.len();
    let n = std::cmp::max(m1, hq).next_power_of_two().max(1 << 10);
    println!("setup: a_query={} b_g1={} l_query={} h_query={}  -> TierZK n = 2^{}", pk.a_query.len(), pk.b_g1_query.len(), pk.l_query.len(), hq, n.trailing_zeros());
    let z = G1Affine::zero();
    write_key(&format!("{out}/keyA.bin"), n, &|k| if k < m1 { pk.a_query[k + 1] } else { z });
    write_key(&format!("{out}/keyB1.bin"), n, &|k| if k < m1 { pk.b_g1_query[k + 1] } else { z });
    write_key(&format!("{out}/keyL.bin"), n, &|k| if k + 1 >= ninp && k < m1 { pk.l_query[k + 1 - ninp] } else { z });
    write_key(&format!("{out}/keyH.bin"), n, &|k| if k < hq { pk.h_query[k] } else { z });
    let z2 = G2Affine::zero();
    write_key_g2(&format!("{out}/keyB2.bin"), n, &|k| if k < m1 { pk.b_g2_query[k + 1] } else { z2 });
    save(&format!("{out}/pk.bin"), &pk);
    let pvk = ark_groth16::prepare_verifying_key(&pk.vk);
    for (b, w) in ws.iter().enumerate() {
        let h = LibsnarkReduction::witness_map_from_matrices::<Fr, GeneralEvaluationDomain<Fr>>(&mat, ninp, r.cons.len(), w).unwrap();
        let (rr, ss) = (Fr::rand(&mut rng), Fr::rand(&mut rng));
        let proof = Groth16::<E, LibsnarkReduction>::create_proof_with_reduction_and_matrices(&pk, rr, ss, &mat, ninp, r.cons.len(), w).unwrap();
        let ok = Groth16::<E, LibsnarkReduction>::verify_proof(&pvk, &proof, &w[1..ninp]).unwrap();
        println!("proof {}: reference arkworks proof verifies = {}", b, ok); assert!(ok);
        write_scalars(&format!("{out}/w{b}.bin"), n, &|k| if k < m1 { w[k + 1] } else { Fr::zero() });
        write_scalars(&format!("{out}/h{b}.bin"), n, &|k| if k < hq { h[k] } else { Fr::zero() });
        save(&format!("{out}/rs{b}.bin"), &(rr, ss)); save(&format!("{out}/ref{b}.bin"), &proof); save(&format!("{out}/full{b}.bin"), &w.to_vec());
        // CPU cross-check of the four G1 MSMs TierZK must reproduce (printed in the same format as TierZK's ext lines)
        let full_tail: Vec<Fr> = (0..m1).map(|k| w[k + 1]).collect();
        let msm = |pts: &[G1Affine], sc: &[Fr]| G1Projective::msm(pts, sc).unwrap().into_affine();
        let lq: Vec<G1Affine> = (0..m1).map(|k| if k + 1 >= ninp { pk.l_query[k + 1 - ninp] } else { z }).collect();
        let sums = [msm(&pk.a_query[1..], &full_tail), msm(&pk.b_g1_query[1..], &full_tail), msm(&lq, &full_tail), msm(&pk.h_query, &h[..hq])];
        for (j, s) in sums.iter().enumerate() { let mut c = Vec::new(); s.serialize_compressed(&mut c).unwrap(); println!("cpu_ref,cfg=arkworks,proof={b},key={j},g1={}", hex(&c)); }
        let s2 = <E as Pairing>::G2::msm(&pk.b_g2_query[1..], &full_tail).unwrap().into_affine();
        { let mut c = Vec::new(); s2.serialize_compressed(&mut c).unwrap(); println!("cpu_ref,cfg=arkworks,proof={b},key=4,g2={}", hex(&c)); }
    }
    fs::write(format!("{out}/meta.txt"), format!("n={n}\nproofs={}\nwires={}\nconstraints={}\npublic={npub}\n", ws.len(), r.n_wires, r.cons.len())).unwrap();
    println!("exported to {out}");
}

fn hex(b: &[u8]) -> String { b.iter().map(|x| format!("{x:02x}")).collect() }
fn unhex(s: &str) -> Vec<u8> { (0..s.len()).step_by(2).map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap()).collect() }

fn assemble(args: &[String]) {
    let (out, log) = (&args[0], &args[1]);
    let pk: ProvingKey<E> = load(&format!("{out}/pk.bin"));
    let pvk = ark_groth16::prepare_verifying_key(&pk.vk);
    let ninp = pk.vk.gamma_abc_g1.len();
    // (tag, cfg, proof) -> [4 sums]
    let mut runs: Vec<(String, String, usize, [Option<G1Affine>; 4], Option<G2Affine>)> = Vec::new();
    for line in fs::read_to_string(log).unwrap().lines() {
        if !(line.starts_with("ext_ref,") || line.starts_with("ext_ring,") || line.starts_with("cpu_ref,")) { continue; }
        let kv: HashMap<&str, &str> = line.split(',').skip(1).filter_map(|x| x.split_once('=')).collect();
        let tag = line.split(',').next().unwrap().to_string(); let cfg = kv["cfg"].to_string();
        let b: usize = kv["proof"].parse().unwrap(); let j: usize = kv["key"].parse().unwrap();
        if j == 4 {   // G2 result (TierZK ring or CPU reference): attach to the earliest run of this (tag, cfg, proof) still missing it
            let p2 = G2Affine::deserialize_compressed(&unhex(kv["g2"])[..]).expect("bad G2 point");
            let pos = runs.iter().position(|r| r.0 == tag && r.1 == cfg && r.2 == b && r.4.is_none());
            match pos { Some(i) => runs[i].4 = Some(p2), None => runs.push((tag, cfg, b, [None; 4], Some(p2))) }
            continue;
        }
        let p = G1Affine::deserialize_compressed(&unhex(kv["g1"])[..]).expect("bad point");
        let pos = runs.iter().position(|r| r.0 == tag && r.1 == cfg && r.2 == b && r.3[j].is_none());
        match pos { Some(i) => runs[i].3[j] = Some(p), None => { let mut a = [None; 4]; a[j] = Some(p); runs.push((tag, cfg, b, a, None)); } }
    }
    let (mut n_ok, mut n_all) = (0, 0);
    for (tag, cfg, b, s, s2) in &runs {
        if s.iter().any(|x| x.is_none()) { println!("{tag} {cfg} proof {b}: incomplete, skipped"); continue; }
        let s: Vec<G1Affine> = s.iter().map(|x| x.unwrap()).collect();
        let (rr, ss): (Fr, Fr) = load(&format!("{out}/rs{b}.bin")); let full: Vec<Fr> = load(&format!("{out}/full{b}.bin"));
        let refp: Proof<E> = load(&format!("{out}/ref{b}.bin"));
        let g2src = if s2.is_some() { "ring" } else { "arkworks" };
        let mk = |s: &[G1Affine]| -> Proof<E> {
            let g_a = pk.delta_g1 * rr + pk.a_query[0] + pk.vk.alpha_g1 + s[0];
            let g1_b = pk.delta_g1 * ss + pk.b_g1_query[0] + pk.beta_g1 + s[1];
            let g2_msm = match s2 { Some(p) => (*p).into(), None => <E as Pairing>::G2::msm(&pk.b_g2_query[1..], &full[1..]).unwrap() };
            let g2_b = pk.vk.delta_g2 * ss + pk.b_g2_query[0] + pk.vk.beta_g2 + g2_msm;
            let g_c = g_a * ss + g1_b * rr - pk.delta_g1 * (rr * ss) + s[2] + s[3];
            Proof { a: g_a.into_affine(), b: g2_b.into_affine(), c: g_c.into_affine() }
        };
        let proof = mk(&s);
        let ok = Groth16::<E, LibsnarkReduction>::verify_proof(&pvk, &proof, &full[1..ninp]).unwrap();
        let same = proof == refp;
        let mut bad = s.clone(); bad[3] = (bad[3] + G1Affine::generator()).into_affine();
        let rejected = !Groth16::<E, LibsnarkReduction>::verify_proof(&pvk, &mk(&bad), &full[1..ninp]).unwrap();
        println!("{tag} cfg={cfg} proof={b}: G2_from={g2src} verifies={ok} equals_reference={same} corrupted_rejected={rejected}");
        n_all += 1; if ok && same && rejected { n_ok += 1; }
    }
    println!("SUMMARY {n_ok}/{n_all} assembled proofs verify, equal the arkworks reference, and reject a corrupted MSM");
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    match a.get(1).map(|s| s.as_str()) {
        Some("export") => export(&a[2..]),
        Some("assemble") => assemble(&a[2..]),
        _ => eprintln!("usage: zkreal export <r1cs> <outdir> <wtns0> [...] | zkreal assemble <outdir> <tierzk_output.txt>"),
    }
}
