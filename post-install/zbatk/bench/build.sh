#!/bin/bash
# wbench（ワッパ測定）を作る。sudo 不要。
set -euo pipefail; HERE="$(cd "$(dirname "$0")" && pwd)"; mkdir -p "$HERE/out"
xcrun clang -O2 -Wall -arch x86_64 "$HERE/wbench.c" -o "$HERE/out/wbench"; echo "$HERE/out/wbench"
