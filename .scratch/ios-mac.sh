#!/bin/bash
set -euo pipefail
action=$1
case "$action" in
  sync) pwd; exit ;;
  model)
    cd TogetherKeepiOS
    swiftc -parse-as-library Sources/Features/Todos/Domain/TodoRepository.swift \
      Sources/Features/Todos/Presentation/TodoDisplayOrder.swift \
      Sources/Features/Todos/Presentation/TodoListModel.swift \
      Tests/TodoDisplayOrderTests.swift -o ../ios-model-tests
    exec ../ios-model-tests ;;
  screenshot) xcrun simctl io "$(cat device)" screenshot screen.png; exit ;;
  logs) exec xcrun simctl spawn "$(cat device)" log stream --style compact --predicate 'process == "TogetherKeepiOS"' ;;
esac
project=(-project TogetherKeepiOS/TogetherKeepiOS.xcodeproj -scheme TogetherKeepiOS -configuration Debug -derivedDataPath "$HOME/.togetherkeep-win/DerivedData")
if [[ $action == build ]]; then
  exec xcodebuild "${project[@]}" -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
fi
id=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
phones=[]
for runtime,devices in json.load(sys.stdin)["devices"].items():
    if ".iOS-" not in runtime: continue
    version=tuple(map(int,runtime.split(".iOS-")[1].split("-")))
    for d in devices:
        if version[0]>=17 and d["name"].startswith("iPhone"):
            phones.append((d["state"]=="Booted",version,d["udid"]))
if not phones: sys.exit("Install an iOS 17+ iPhone Simulator in Xcode.")
print(max(phones)[2])')
echo "$id" > device
xcrun simctl bootstatus "$id" -b
if [[ $action == run ]]; then
  xcodebuild "${project[@]}" -destination "id=$id" CODE_SIGNING_ALLOWED=NO build
  open -a Simulator --args -CurrentDeviceUDID "$id"
  xcrun simctl install "$id" "$HOME/.togetherkeep-win/DerivedData/Build/Products/Debug-iphonesimulator/TogetherKeepiOS.app"
  xcrun simctl launch --terminate-running-process "$id" com.togetherkeep.ios
  ln -sfn "$PWD" ../current
elif [[ $action == test ]]; then
  python3 -u TogetherKeepiOS/Tests/run_candidate_backend.py "$PWD" --db "$PWD/test.sqlite3" >backend.log 2>&1 &
  pid=$!
  trap 'kill "$pid" 2>/dev/null || true' EXIT
  for n in {1..15}; do
    sleep 1
    kill -0 "$pid" || { cat backend.log; exit 1; }
    if curl -fsS http://127.0.0.1:8787/health; then break; fi
  done
  curl -fsS http://127.0.0.1:8787/health
  kill -0 "$pid"
  python3 TogetherKeepiOS/Tests/make_avatar_fixture.py "$PWD/avatar.png"
  xcrun simctl addmedia "$id" "$PWD/avatar.png"
  xcodebuild "${project[@]}" -destination "id=$id" -parallel-testing-enabled NO -resultBundlePath "$PWD/ui.xcresult" -only-testing:TogetherKeepiOSUITests/CollaborationTests CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES test
fi
