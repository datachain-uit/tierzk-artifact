#!/bin/bash
source $HOME/env.sh; cd $HOME/data/work/tierzk
SPPARK=$HOME/data/work/sppark
BLST_ROOT=$(dirname $(dirname $(find $HOME/data/.cargo/registry/src -name blst.h | head -1)))
BLST_LIBDIR=$(dirname $(ls $HOME/data/target/release/build/blst-*/out/libblst.a | head -1))
nvcc -std=c++17 -O3 -arch=sm_120 -D__ADX__ -DFEATURE_BLS12_381 -DTAKE_RESPONSIBILITY_FOR_ERROR_MESSAGE -Xcompiler -pthread -I$SPPARK -I$BLST_ROOT/src -I$BLST_ROOT/bindings tierzk_groth16_v13p2.cu -x cu $SPPARK/util/all_gpus.cpp -L$BLST_LIBDIR -lblst -lpthread -o tierzk_groth16_v13p2 2>&1 | grep -v 'Wno\|deprecated\|declared but never referenced\|^$' | grep -B2 -A6 -i "error" | head -60
ls -la tierzk_groth16_v13p2 2>/dev/null || echo "BUILD FAILED"
