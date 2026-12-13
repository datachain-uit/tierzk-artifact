#!/usr/bin/env bash
# End-to-end test of the channel on a local machine: runs specs/smoke.toml, results in results/<machine>/E0/.
source "$(dirname "$0")/../common.sh"
require_clean
require_quiet
python3 harness/bench.py run specs/smoke.toml --machine "$LAB_MACHINE"
