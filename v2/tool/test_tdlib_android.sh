#!/usr/bin/env bash
set -eu
if [[ "${GITHUB_REF:-}" != refs/heads/main && -z "${TG_API_HASH:-}" ]]; then
  flutter test --no-pub integration_test/tdlib_test.dart -d emulator-5554
  exit
fi
flutter test --no-pub integration_test/tdlib_test.dart -d emulator-5554 \
  --dart-define=TELEGRAM_API_ID="$TG_API_ID" --dart-define=TELEGRAM_API_HASH="$TG_API_HASH"
