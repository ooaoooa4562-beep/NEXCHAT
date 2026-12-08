#!/usr/bin/env bash
set -eu
flutter test --no-pub integration_test/tdlib_test.dart -d emulator-5554 \
  --dart-define=TELEGRAM_API_ID="$TG_API_ID" --dart-define=TELEGRAM_API_HASH="$TG_API_HASH"
