pragma circom 2.0.0;
include "circomlib/circuits/poseidon.circom";
include "circomlib/circuits/mux1.circom";
template Merkle(D) { signal input leaf; signal input path[D]; signal input idx[D]; signal output root;
  component h[D]; component m[D][2]; signal cur[D+1]; cur[0] <== leaf;
  for (var i=0;i<D;i++) { idx[i]*(1-idx[i]) === 0;
    m[i][0] = Mux1(); m[i][0].c[0] <== cur[i]; m[i][0].c[1] <== path[i]; m[i][0].s <== idx[i];
    m[i][1] = Mux1(); m[i][1].c[0] <== path[i]; m[i][1].c[1] <== cur[i]; m[i][1].s <== idx[i];
    h[i] = Poseidon(2); h[i].inputs[0] <== m[i][0].out; h[i].inputs[1] <== m[i][1].out; cur[i+1] <== h[i].out; }
  root <== cur[D]; }
template Many(N, D) { signal input leaf[N]; signal input path[N][D]; signal input idx[N][D]; signal output root[N];
  component t[N]; for (var k=0;k<N;k++) { t[k] = Merkle(D); t[k].leaf <== leaf[k]; for (var i=0;i<D;i++) { t[k].path[i] <== path[k][i]; t[k].idx[i] <== idx[k][i]; } root[k] <== t[k].root; } }
component main = Many(8, 20);
