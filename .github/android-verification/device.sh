#!/usr/bin/env bash
set -euo pipefail
root="$PWD"
evidence="$root/evidence"
work="$RUNNER_TEMP/android-validation"
todo_app=2cc9823b50b76d619f78e1885dba2342312ad33b
todo_backend=f460bdfc32b33923399258cd1a9b1c4ed17b782f
profile_app=ce334f909915e85af06f8b535113e9fcb80c6f4b
profile_backend=c22de6469f07867a5ecddb8d0eb7737b5acbc116
legacy_backend=8946a0987963c8724f90fc41ef8c5f70b3a4ddb5
app_id=com.togetherkeep.android
export ANDROID_SERIAL=emulator-5554

build() {
  git fetch --no-tags origin "$todo_app" "$todo_backend" "$profile_app" "$profile_backend" "$legacy_backend"
  printf 'Todo Android %s\nTodo backend %s\nProfile Android %s\nProfile backend %s\nMigration origin %s\n' \
    "$todo_app" "$todo_backend" "$profile_app" "$profile_backend" "$legacy_backend" > "$evidence/candidates.txt"
  for feature in todo profile; do
    local ref_var="${feature}_app"
    mkdir -p "$work/$feature"
    git archive "${!ref_var}" TogetherKeepAndroid | tar -x -C "$work/$feature"
    (
      cd "$work/$feature/TogetherKeepAndroid"
      ./gradlew --no-daemon :app:assembleDebug
      sha256sum app/build/outputs/apk/debug/app-debug.apk
    ) 2>&1 | tee "$evidence/$feature-build.txt"
  done
  git show "$todo_backend:service/server.py" > "$work/todo-server.py"
  mkdir -p "$evidence/profile" "$evidence/todo"
  git show "$legacy_backend:service/server.py" > "$evidence/profile/legacy-server.py"
  git show "$profile_backend:service/server.py" > "$evidence/profile/profile-server.py"
}

device() {
  local emulator="$ANDROID_HOME/emulator/emulator"
  local adb="$ANDROID_HOME/platform-tools/adb"
  local avd_pid backend_pid=''
  cleanup() {
    if [[ -n "${backend_pid:-}" ]]; then kill "$backend_pid" 2>/dev/null || true; fi
    timeout 12 "$adb" logcat -d > "$evidence/logcat-final.txt" || true
    timeout 12 "$adb" emu kill || true
    kill "$avd_pid" 2>/dev/null || true
    wait "$avd_pid" 2>/dev/null || true
  }
  echo no | avdmanager create avd --force --name validation --package 'system-images;android-35;google_apis;x86_64' --device pixel_5
  "$emulator" -avd validation -port 5554 -accel on -no-window -gpu swiftshader -noaudio -no-boot-anim -no-snapshot > "$evidence/emulator.log" 2>&1 &
  avd_pid=$!
  trap cleanup EXIT
  timeout 240 "$adb" wait-for-device
  for i in {1..120}; do
    if [[ "$("$adb" shell getprop sys.boot_completed | tr -d '\r')" == 1 ]]; then break; fi
    sleep 2
  done
  [[ "$("$adb" shell getprop sys.boot_completed | tr -d '\r')" == 1 ]]
  "$adb" shell getprop > "$evidence/device.txt"
  "$adb" shell input keyevent KEYCODE_WAKEUP
  "$adb" shell wm dismiss-keyguard
  "$adb" shell settings put global window_animation_scale 0
  "$adb" shell settings put global transition_animation_scale 0
  "$adb" shell settings put global animator_duration_scale 0
  "$adb" install "$work/todo/TogetherKeepAndroid/app/build/outputs/apk/debug/app-debug.apk"
  local todo_status=0 profile_status=0
  python3 -u "$work/todo-server.py" --port 18787 --db "$work/todo.sqlite" > "$evidence/todo/server.log" 2>&1 &
  backend_pid=$!
  for i in {1..20}; do
    if curl -s -o /dev/null http://127.0.0.1:18787/state; then break; fi
    sleep 1
  done
  set +e
  timeout 420 python3 -u "$work/todo/TogetherKeepAndroid/tests/todo_v14_device.py" \
    --adb "$adb" --serial "$ANDROID_SERIAL" --host-url http://127.0.0.1:18787 \
    --emulator-url http://10.0.2.2:18787 --db "$work/todo.sqlite" --evidence "$evidence/todo" \
    2>&1 | tee "$evidence/todo/results.txt"
  todo_status=${PIPESTATUS[0]}
  kill "$backend_pid"
  wait "$backend_pid" 2>/dev/null
  backend_pid=''
  "$adb" logcat -d > "$evidence/todo/logcat.txt"
  "$adb" uninstall "$app_id"
  local clean_status=$?
  if [[ "$clean_status" == 0 ]]; then
    timeout 420 python3 -u "$root/.github/android-verification/profile-device.py" \
      "$evidence/profile" "$work/profile/TogetherKeepAndroid/app/build/outputs/apk/debug/app-debug.apk" \
      2>&1 | tee "$evidence/profile/results.txt"
    profile_status=${PIPESTATUS[0]}
  else
    profile_status=$clean_status
  fi
  set -e
  printf 'todo exit=%s\nprofile exit=%s\n' "$todo_status" "$profile_status" | tee "$evidence/results.txt"
  [[ "$todo_status" == 0 && "$profile_status" == 0 ]]
}

case "$1" in
  build) build ;;
  device) device ;;
  *) exit 2 ;;
esac
