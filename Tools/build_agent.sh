#!/bin/bash
# DuoChess build helper. Start it once in Terminal and leave it running:
#   ~/Documents/work/aincradapps/DuoChess/Tools/build_agent.sh
# It waits for a request file in .build/, runs it with Apple's command-line
# tools, and writes the results next to it. Press Control-C to stop it.
set -u
cd "$(dirname "$0")/.." || exit 1
root="$PWD"; out="$root/.build"; mkdir -p "$out"
request="$out/request"; log="$out/log.txt"; status="$out/status.txt"
derived="$out/DerivedData"
app="$derived/Build/Products/Debug-iphonesimulator/DuoChessLab.app"
bundle="com.aincradapps.duochess"

echo "DuoChess build helper is waiting for requests. Leave this window open."
xcodebuild -version
while true; do
  if [ -f "$request" ]; then
    cmd="$(cat "$request")"; rm -f "$request"
    echo "$(date '+%H:%M:%S') running: $cmd"
    echo "running $cmd" > "$status"
    {
      echo "== $cmd at $(date)"
      bash "$root/Tools/agent_task.sh" "$cmd"
      echo "== exit $?"
    } > "$log" 2>&1
    echo "done $cmd $(tail -1 "$log")" > "$status"
    echo "$(date '+%H:%M:%S') finished: $(tail -1 "$log")"
  fi
  sleep 2
done
