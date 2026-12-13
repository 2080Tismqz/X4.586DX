#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
mkdir -p build/lockstep
python3 sim/lockstep/build.py >build/lockstep/compile.log 2>&1 || {
    tail -60 build/lockstep/compile.log >&2
    exit 1
}
python3 sim/lockstep/run.py >build/lockstep/results.log 2>&1 || {
    cat build/lockstep/results.log >&2
    exit 1
}
cat build/lockstep/results.log
python3 sim/lockstep/negative.py >build/lockstep/negative.log 2>&1 || {
    cat build/lockstep/negative.log >&2
    exit 1
}
cat build/lockstep/negative.log
