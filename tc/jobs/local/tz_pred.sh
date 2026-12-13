#!/usr/bin/env bash
# E9 part 1 (any lab machine): equivalence test of the model extension, then the registered predictions of E7 and E8 (pred_rm.py).
source "$(dirname "$0")/../common.sh"
require_clean
python3 harness/bench.py run specs/e9_pred.toml --machine "$LAB_MACHINE"
