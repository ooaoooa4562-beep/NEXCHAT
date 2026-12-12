#!/usr/bin/env bash
set -euo pipefail
mkdir -p qa-report
apk=qa-artifact/app-debug.apk
test -s "$apk"
sha256sum "$apk" | tee qa-report/artifact-sha256.txt
adb install -r "$apk" | tee qa-report/install.txt
adb shell am start -W -n com.nexchat.nexchat/.MainActivity | tee qa-report/start.txt
# Verify actual Flutter accessibility tree, not just am start exit status.
found=0
for attempt in $(seq 1 15); do
  sleep 2
  adb shell uiautomator dump /sdcard/nexqa.xml >/dev/null 2>&1 || continue
  adb pull /sdcard/nexqa.xml qa-report/login.xml >/dev/null 2>&1 || continue
  if grep -q 'Войти' qa-report/login.xml; then found=1; break; fi
done
adb exec-out screencap -p >qa-report/login.png
if [[ "$found" != 1 ]]; then echo 'APK login screen missing'; exit 1; fi
echo 'Exact downloaded APK installed and login screen verified' | tee qa-report/smoke.txt
adb shell dumpsys meminfo com.nexchat.nexchat >qa-report/login-meminfo.txt
adb shell am force-stop com.nexchat.nexchat
adb install -r "$apk" | tee qa-report/update.txt
# The isolated QA build uses the runner's debug signing key, which differs
# from the downloaded artifact. Remove only the disposable emulator install.
adb uninstall com.nexchat.nexchat | tee qa-report/isolated-reinstall.txt
# Grant the virtual microphone only to the disposable QA install whenever Flutter
# installs it. Android's production runtime permission dialog stays enabled.
(
  for attempt in $(seq 1 300); do
    if adb shell pm path com.nexchat.nexchat | grep -q package:; then
      adb shell pm grant com.nexchat.nexchat android.permission.RECORD_AUDIO || true
    fi
    sleep 2
  done
) >qa-report/microphone-permission.txt 2>&1 &
grant_pid=$!
trap 'kill "$grant_pid" 2>/dev/null || true' EXIT
# Independent speed/typing/delivery suite, before media tests.
set +e
flutter test integration_test/chat_performance_test.dart -d emulator-5554 \
  --dart-define=NEXCHAT_QA_TIMINGS=true \
  --dart-define=API_URL=https://10.0.2.2:8443 \
  --dart-define=QA_CA="$(base64 -w0 /tmp/nexqa.crt)" 2>&1 | tee qa-report/chat-performance.txt
perf_status=$?
grep 'NEXCHAT_PERF' qa-report/chat-performance.txt >qa-report/performance-metrics.txt || true
adb shell am force-stop com.nexchat.nexchat
adb shell pm clear com.nexchat.nexchat
adb shell pm grant com.nexchat.nexchat android.permission.RECORD_AUDIO
# A separate test build connects only to the isolated local TLS server.
# The CA override lives exclusively inside integration_test, not production code.
flutter test integration_test/chat_roundtrip_test.dart -d emulator-5554 \
  --dart-define=NEXCHAT_QA_TIMINGS=true \
  --dart-define=API_URL=https://10.0.2.2:8443 \
  --dart-define=QA_CA="$(base64 -w0 /tmp/nexqa.crt)" 2>&1 | tee qa-report/chat-roundtrip.txt
roundtrip_status=$?
set -e
printf 'performance=%s\nroundtrip=%s\n' "$perf_status" "$roundtrip_status" | tee qa-report/suite-status.txt
if [[ "$perf_status" != 0 || "$roundtrip_status" != 0 ]]; then exit 1; fi
