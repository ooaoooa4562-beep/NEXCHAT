#!/usr/bin/env bash
# Disposable GitHub Android emulator only. Never uninstall on a user device.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true ]]
[[ "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" == 1 ]]
package=com.nexchat.nexchat
apk=qa-artifact/app-debug.apk
mkdir -p qa-abi
sha256sum "$apk" | tee qa-abi/apk.sha256
abis=$(adb shell getprop ro.product.cpu.abilist | tr -d '\r')
echo "Guest ABIs $abis" | tee qa-abi/results.txt
adb shell getprop ro.dalvik.vm.native.bridge | tee -a qa-abi/results.txt
failed=0
for abi in x86_64 arm64-v8a armeabi-v7a; do
  if [[ ",$abis," != *",$abi,"* ]]; then
    echo "$abi unsupported in this image, no installation test" | tee -a qa-abi/results.txt
    continue
  fi
  if adb shell pm path "$package" | grep -q '^package:'; then adb uninstall "$package"; fi
  if ! adb install --abi "$abi" "$apk" | tee "qa-abi/$abi-install.txt"; then
    echo "$abi install failed" | tee -a qa-abi/results.txt
    failed=1
    continue
  fi
  adb shell dumpsys package "$package" | grep 'primaryCpuAbi=' >"qa-abi/$abi-cpu.txt"
  if ! grep -Fq "primaryCpuAbi=$abi" "qa-abi/$abi-cpu.txt"; then
    echo "$abi installed with wrong ABI" | tee -a qa-abi/results.txt
    failed=1
    continue
  fi
  adb shell am start -W -n "$package/.MainActivity" | tee "qa-abi/$abi-start.txt"
  ok=0
  for attempt in $(seq 1 20); do
    sleep 2
    adb shell uiautomator dump "/sdcard/login-$abi.xml" >/dev/null 2>&1 || continue
    if adb shell cat "/sdcard/login-$abi.xml" | grep -q 'Войти'; then ok=1; break; fi
  done
  adb exec-out screencap -p >"qa-abi/$abi.png"
  if [[ "$ok" != 1 ]]; then
    echo "$abi installed, login not observed" | tee -a qa-abi/results.txt
    failed=1
    continue
  fi
  adb shell am force-stop "$package"
  adb install -r --abi "$abi" "$apk" | tee "qa-abi/$abi-reinstall.txt"
  echo "$abi installed, login observed, same APK reinstalled" | tee -a qa-abi/results.txt
done
exit "$failed"
