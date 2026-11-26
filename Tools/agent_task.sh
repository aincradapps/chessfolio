#!/bin/bash
# One request for the build helper. Read fresh for every request, so it can
# change without restarting the helper. Usage: agent_task.sh <request>
set -u
cd "$(dirname "$0")/.." || exit 1
root="$PWD"; out="$root/.build"
derived="$out/DerivedData"
app="$derived/Build/Products/Debug-iphonesimulator/DuoChessLab.app"
bundle="com.aincradapps.duochess"

simulator_id() {
  xcrun simctl list devices available | grep -m1 "${SIM_NAME:-iPhone Duo}" | grep -oE '[0-9A-F-]{36}'
}

build() {
  local id; id="$(simulator_id)"
  [ -n "$id" ] || { echo "No iPhone Duo simulator found"; return 1; }
  echo "Simulator: $id"
  xcodebuild -project DuoChess.xcodeproj -scheme DuoChessLab \
    -destination "id=$id" -derivedDataPath "$derived" build 2>&1 \
    | tee "$out/build-full.txt" \
    | grep -E "error:|warning: .*(/App/|/Shared/|/Widgets/|/Bridge/)|BUILD (SUCCEEDED|FAILED)" | head -200
  grep -q "BUILD SUCCEEDED" "$out/build-full.txt"
}

screenshot() {
  local id="$1" name="${2:-screen}"
  rm -f "$out/$name"-*.png
  # The iPhone Duo simulator has two displays: 3 is the inner, 1 is the outer.
  xcrun simctl io "$id" screenshot --type=png --display=3 "$out/$name-inner.png" 2>&1 | tail -1
  xcrun simctl io "$id" screenshot --type=png --display=1 "$out/$name-outer.png" 2>&1 | tail -1
}

launch() {
  local id; id="$(simulator_id)"
  xcrun simctl boot "$id" 2>/dev/null
  open -a Simulator --args -CurrentDeviceUDID "$id" 2>/dev/null
  xcrun simctl bootstatus "$id" -b >/dev/null 2>&1
  xcrun simctl install "$id" "$app" 2>&1
  xcrun simctl terminate "$id" "$bundle" >/dev/null 2>&1
  xcrun simctl launch "$id" "$bundle" ${LAUNCH_ARGS:-} 2>&1
  sleep "${1:-6}"
  screenshot "$id" screen
  report "$id"
}

report() {
  local data; data="$(xcrun simctl get_app_container "$1" "$bundle" data 2>/dev/null)"
  if [ -n "$data" ] && cp "$data/Documents/duochess-lab-report.txt" "$out/report.txt" 2>/dev/null; then
    echo "Report copied"
  else
    echo "No report yet"
  fi
}

archive_app() {
  local number; number="$(date +%Y%m%d%H%M)"
  echo "Build number: $number"
  rm -rf "$out/DuoChessLab.xcarchive"
  xcodebuild -project DuoChess.xcodeproj -scheme DuoChessLab -configuration Release \
    -destination "generic/platform=iOS" -archivePath "$out/DuoChessLab.xcarchive" \
    -derivedDataPath "$out/DerivedData-device" CURRENT_PROJECT_VERSION="$number" "$@" archive 2>&1 \
    | tee "$out/archive-full.txt" \
    | grep -E "error:|requires a provisioning|No Account|No profiles|ARCHIVE (SUCCEEDED|FAILED)" | head -100
  grep -q "ARCHIVE SUCCEEDED" "$out/archive-full.txt" && du -sh "$out/DuoChessLab.xcarchive"
}

upload_archive() {
  [ -d "$out/DuoChessLab.xcarchive" ] || { echo "No archive yet"; return 1; }
  cat > "$out/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$(cat "$out/team.txt")</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>testFlightInternalTestingOnly</key><true/>
</dict>
</plist>
PLIST
  xcodebuild -exportArchive -archivePath "$out/DuoChessLab.xcarchive" \
    -exportOptionsPlist "$out/ExportOptions.plist" -exportPath "$out/export" -allowProvisioningUpdates 2>&1 \
    | tee "$out/upload-full.txt" | grep -vE "^\s*$" | tail -40
  grep -qE "EXPORT SUCCEEDED|Upload succeeded|Uploaded" "$out/upload-full.txt"
}

case "${1:-}" in
  build) build ;;
  run) build && launch 8 ;;
  screenshot) id="$(simulator_id)"; screenshot "$id" screen; report "$id" ;;
  bridge) CXX=clang++ Engine/BridgeTests/run.sh Engine/Stockfish/src Engine/Networks "$out/bridge" \
            -arch arm64 -march=armv8.2-a+dotprod -DUSE_NEON=8 -DUSE_NEON_DOTPROD ;;
  ios26-*) export IPHONE_SIM="ECFCE36A-C083-4DC6-9434-976589DA4338"; exec bash "$0" "${1#ios26-}" ;;
  iphone-autorun-*) export SIM_NAME="${IPHONE_SIM:-1658D0D1-42E6-462C-92F6-14724FC3DD87}"; exec bash "$0" "${1#iphone-}" ;;
  autorun-*) test="${1#autorun-}"; build || exit 1
     id="$(simulator_id)"; data="$(xcrun simctl get_app_container "$id" "$bundle" data 2>/dev/null)"
     [ -n "$data" ] && rm -f "$data/Documents/duochess-lab-report.txt"
     LAUNCH_ARGS="-autorun $test" launch 5
     for i in $(seq 1 150); do sleep 4; report "$id" >/dev/null; grep -q "autorun\] finished" "$out/report.txt" 2>/dev/null && break; done
     screenshot "$id" screen; cat "$out/report.txt" ;;
  teams) defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>&1 | grep -E "teamID|teamName|teamType|isFreeProvisioningTeam|^ *[{}(]|=  *[(]"
         [ -f "$out/team.txt" ] && echo "Selected team: $(cat "$out/team.txt")" ;;
  archive-unsigned) archive_app CODE_SIGNING_ALLOWED=NO ;;
  archive) [ -s "$out/team.txt" ] || { echo "No team in .build/team.txt"; exit 1; }
           archive_app DEVELOPMENT_TEAM="$(cat "$out/team.txt")" -allowProvisioningUpdates ;;
  upload) upload_archive ;;
  testflight) [ -s "$out/team.txt" ] || { echo "No team in .build/team.txt"; exit 1; }
              archive_app DEVELOPMENT_TEAM="$(cat "$out/team.txt")" -allowProvisioningUpdates && upload_archive ;;
  inspect) plist="$out/DuoChessLab.xcarchive/Products/Applications/DuoChessLab.app/Info.plist"
           for key in CFBundleIdentifier CFBundleVersion CFBundleShortVersionString CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName ITSAppUsesNonExemptEncryption MinimumOSVersion UIDeviceFamily; do
             printf "%s: " "$key"; /usr/libexec/PlistBuddy -c "Print :$key" "$plist" 2>&1 | tr '\n' ' '; echo; done
           ls "$out/DuoChessLab.xcarchive/Products/Applications/DuoChessLab.app" | grep -E "nnue|Assets|PlugIns|AppIcon" ;;
  games-shot) build && LAUNCH_ARGS="-samplegames ${THEME_ARGS:-}" launch 8; id="$(simulator_id)"; screenshot "$id" screen ;;
  themes-shot) build && LAUNCH_ARGS="-themespage" launch 8; id="$(simulator_id)"; screenshot "$id" screen ;;
  home-video) build || exit 1; id="$(simulator_id)"; rm -f "$out/home.mp4"
     xcrun simctl boot "$id" 2>/dev/null; xcrun simctl install "$id" "$app"; xcrun simctl terminate "$id" "$bundle" >/dev/null 2>&1
     xcrun simctl io "$id" recordVideo --display=1 --codec=h264 --force "$out/home.mp4" & rec=$!
     sleep 1; xcrun simctl launch "$id" "$bundle" -fen r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/2N2N2/PPPP1PPP/R1BQK2R_w_KQkq_-_6_5 -autohome
     sleep 14; kill -INT $rec; wait $rec; ls -la "$out/home.mp4" ;;
  make-iphone) xcrun simctl create "Test iPhone 17 Pro Max" "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max" "com.apple.CoreSimulator.SimRuntime.iOS-27-1" ;;
  runtimes) xcrun simctl list runtimes -j | python3 -c "import json,sys; d=json.load(sys.stdin); [print(r['name'], r.get('isAvailable'), [t['name'] for t in r.get('supportedDeviceTypes',[]) if 'iPhone' in t['name']][-8:]) for r in d['runtimes'] if 'iOS 2' in r['name']]" ;;
  list-sims) xcrun simctl list devices available | grep -E "^-- |iPhone (17|Duo|Air)" ;;
  iphone-shot) SIM_NAME="${IPHONE_SIM:-1658D0D1-42E6-462C-92F6-14724FC3DD87}"; export SIM_NAME; build && LAUNCH_ARGS="${SHOT_ARGS:-}" launch 10; id="$(simulator_id)"; xcrun simctl io "$id" screenshot --type=png "$out/iphone.png" ;;
  iphone-settings) SIM_NAME="${IPHONE_SIM:-1658D0D1-42E6-462C-92F6-14724FC3DD87}"; export SIM_NAME; build && LAUNCH_ARGS="-themespage" launch 8; id="$(simulator_id)"; xcrun simctl io "$id" screenshot --type=png "$out/iphone-settings.png"; xcrun simctl spawn "$id" true ;;
  shots) SIM_NAME="${IPHONE_SIM:-ECFCE36A-C083-4DC6-9434-976589DA4338}"; export SIM_NAME; build || exit 1; id="$(simulator_id)"; mkdir -p "$out/shots"
     xcrun simctl boot "$id" 2>/dev/null; xcrun simctl bootstatus "$id" -b >/dev/null 2>&1; xcrun simctl install "$id" "$app"
     xcrun simctl status_bar "$id" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 2>/dev/null
     while IFS='|' read -r name args wait; do
       [ -z "$name" ] && continue
       xcrun simctl terminate "$id" "$bundle" >/dev/null 2>&1
       xcrun simctl launch "$id" "$bundle" $args >/dev/null 2>&1; sleep "${wait:-9}"
       xcrun simctl io "$id" screenshot --type=png "$out/shots/$name.png" 2>&1 | tail -1
     done < "$root/Tools/shots.txt" ;;
  iphone-game) SIM_NAME="${IPHONE_SIM:-1658D0D1-42E6-462C-92F6-14724FC3DD87}"; export SIM_NAME; build && LAUNCH_ARGS="-fen r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/2N2N2/PPPP1PPP/R1BQK2R_w_KQkq_-_6_5" launch 10; id="$(simulator_id)"; xcrun simctl io "$id" screenshot --type=png "$out/iphone-game.png" ;;
  demo) build && LAUNCH_ARGS="-fen r1bqk2r/pppp1ppp/2n2n2/2b1p3/2B1P3/2N2N2/PPPP1PPP/R1BQK2R_w_KQkq_-_6_5 ${THEME_ARGS:-}" launch 8 ;;
  snapshots) build || exit 1; id="$(simulator_id)"; data="$(xcrun simctl get_app_container "$id" "$bundle" data 2>/dev/null)"
     [ -n "$data" ] && rm -rf "$data/Documents/snapshots"
     LAUNCH_ARGS="-snapshots" launch 20
     data="$(xcrun simctl get_app_container "$id" "$bundle" data)"; mkdir -p "$out/snapshots"
     cp "$data"/Documents/snapshots/*.png "$out/snapshots/" && ls "$out/snapshots" ;;
  pull) id="$(simulator_id)"; data="$(xcrun simctl get_app_container "$id" "$bundle" data)"; mkdir -p "$out/snapshots"
        cp "$data"/Documents/snapshots/*.png "$out/snapshots/" && ls "$out/snapshots" | tail -5 ;;
  probe) for t in zstd unzstd brew curl python3; do printf "%s: " $t; command -v $t || echo missing; done
         python3 -c "import zstandard; print('zstandard', zstandard.__version__)" 2>&1 | tail -1
         curl -sI https://database.lichess.org/lichess_db_puzzle.csv.zst | grep -iE "^HTTP|content-length" ;;
  puzzles) [ -f "$out/puzzles.csv.zst" ] || curl -sL -o "$out/puzzles.csv.zst" https://database.lichess.org/lichess_db_puzzle.csv.zst
           ls -la "$out/puzzles.csv.zst"
           zstd -dc "$out/puzzles.csv.zst" | python3 Tools/pick_puzzles.py && ls -la App/Resources/puzzles.csv && head -3 App/Resources/puzzles.csv ;;
  puzzlecheck) xcrun swiftc -O App/Game/Position.swift Tools/puzzlecheck/main.swift -o "$out/puzzlecheck" 2>&1 | head -20 && "$out/puzzlecheck" ;;
  perft) xcrun swiftc -O App/Game/Position.swift App/Game/GameSetup.swift App/Game/GameStore.swift App/Game/PGN.swift App/Game/Openings.swift Tools/perft/main.swift -o "$out/perft" 2>&1 | head -40 && "$out/perft" ;;
  version) xcodebuild -version; xcrun simctl list devices available; xcodebuild -showsdks ;;
  posture-help) id="$(simulator_id)"; xcrun simctl io "$id" screenConfig help 2>&1; xcrun simctl io "$id" screenConfig list 2>&1; xcrun simctl help 2>&1 | grep -iE "posture|hinge|fold|device" ;;
  simctl-help) xcrun simctl io help 2>&1; xcrun simctl help 2>&1 | head -60 ;;
  *) echo "Unknown request: ${1:-}" ;;
esac
