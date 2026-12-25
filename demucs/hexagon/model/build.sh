#!/bin/bash
# From nothing to the program and its check: kernels, the simulator's two parts, the layers, the one program, the threads' lists.
# Needs work/weights.npz, work/loudest-*.pkl and work/passage*.* (weights.py, loudest.py, passage.py), PSC_ROOT, pwsh, qemu-hexagon, clang with lld, gcc.
set -e; cd "$(dirname "$0")"; export DEMUCS_WORK=${DEMUCS_WORK:-$PWD/work}; W=$DEMUCS_WORK; P=${PYTHON:-python3}; mkdir -p $W/kernels $W/run
pwsh -NoProfile -File Export-Kernels.ps1 -Out $W/kernels -All
clang --target=hexagon-unknown-linux-musl -mcpu=hexagonv73 -mhvx -mhvx-length=128B -O2 -ffreestanding -nostdlib -static -fuse-ld=lld -mllvm -hexagon-small-data-threshold=0 -G0 runner.c -o $W/runner
gcc -O3 -march=native hmx_host.c -o $W/hmx_host
$P steps.py; PYTHON=$P ./chain.sh; $P program.py build; $P program.py emulate
OUT=$W/job $P threads.py
