#!/bin/bash
# Usage: run.sh <Stockfish src dir> <network dir> <output dir> [extra compiler flags]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; src="$1"; nets="$2"; out="$3"; shift 3
mkdir -p "$out"
CXX="${CXX:-c++}"
FLAGS=(-std=c++17 -O3 -DNDEBUG -DIS_64BIT -DUSE_POPCNT -DUSE_PTHREADS -DNNUE_EMBEDDING_OFF -fno-exceptions -pthread -I"$src" -I"$here/../Bridge" "$@")
objs=()
pids=0
for f in $(cd "$src" && find . -name '*.cpp' ! -name main.cpp | sed 's|^\./||'); do
  o="$out/$(echo "$f" | tr '/' '_').o"; objs+=("$o")
  if [ ! -f "$o" ]; then "$CXX" "${FLAGS[@]}" -c "$src/$f" -o "$o" & pids=$((pids+1)); fi
  if [ "$pids" -ge "$(nproc)" ]; then wait; pids=0; fi
done
wait
"$CXX" "${FLAGS[@]}" -c "$here/../Bridge/sf_bridge.cpp" -o "$out/sf_bridge.o"
"$CXX" "${FLAGS[@]}" -c "$here/bridge_test.cpp" -o "$out/bridge_test.o"
"$CXX" -pthread "${objs[@]}" "$out/sf_bridge.o" "$out/bridge_test.o" -o "$out/bridge_test"
"$out/bridge_test" "$nets" 2050811
