#!/usr/bin/env bash
set -euo pipefail
umask 077
config=$(mktemp --suffix=.json)
trap 'rm -f "$config"' EXIT
python3 - "$config" <<'PYCONFIG'
import json, os, sys
with open(sys.argv[1], "w") as f:
    json.dump({"TELEGRAM_API_ID": os.environ.get("TG_API_ID") or "0",
               "TELEGRAM_API_HASH": os.environ.get("TG_API_HASH", "")}, f)
PYCONFIG
if [[ "${1:-debug}" == release ]]; then
  flutter build apk --release --no-pub --build-number="$(git rev-list --count HEAD)" --dart-define-from-file="$config"
else
  flutter build apk --debug --no-pub --dart-define-from-file="$config"
fi
