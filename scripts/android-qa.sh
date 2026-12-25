#!/usr/bin/env bash
# CI only: a fresh emulator, a debug build and a local file-backed fixture.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true ]] || { printf 'Use a disposable Actions runner.\n' >&2; exit 2; }
[[ $(adb shell getprop ro.kernel.qemu | tr -d '\r') == 1 ]] || { printf 'Expected emulator.\n' >&2; exit 2; }
node mobile/android/tools/test-server.mjs &
fixture=$!
cleanup() {
  adb reverse --remove tcp:4777 || true
  kill "$fixture" 2>/dev/null || true
  wait "$fixture" 2>/dev/null || true
}
trap cleanup EXIT
curl --fail --silent --show-error --retry 8 --retry-connrefused --retry-delay 1 http://127.0.0.1:4777/__reset -o /dev/null
adb reverse tcp:4777 tcp:4777
adb install -r -t mobile/android/app/build/outputs/apk/debug/app-debug.apk
adb install -r -t mobile/android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
status=0
for suite in NativeTests GamesFeatureChecks; do
  report="$RUNNER_TEMP/$suite.log"
  if ! timeout 540 adb shell am instrument -w -r "app.asechka.android.tests/app.asechka.android.$suite" | tr -d '\r' | tee "$report"; then
    status=1
  fi
  if ! grep -Fq 'PASS:' "$report" || ! grep -Fxq 'INSTRUMENTATION_CODE: -1' "$report"; then
    printf '::error::%s did not finish successfully.\n' "$suite"
    status=1
  fi
done
exit "$status"
