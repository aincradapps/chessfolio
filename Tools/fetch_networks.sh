#!/bin/bash
# Downloads the two Stockfish 18 networks and checks them against their names.
set -euo pipefail
cd "$(dirname "$0")/../Engine/Networks"
base=https://media.githubusercontent.com/media/official-stockfish/networks/master
for net in nn-c288c895ea92.nnue nn-37f18f62d772.nnue; do
  [ -f "$net" ] || curl -fsSL -o "$net" "$base/$net"
  [ "$(shasum -a 256 "$net" 2>/dev/null | cut -c1-12 || sha256sum "$net" | cut -c1-12)" = "${net:3:12}" ] || { echo "Bad hash: $net"; exit 1; }
done
echo "Networks ready."
