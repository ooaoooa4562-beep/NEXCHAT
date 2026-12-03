#!/usr/bin/env python3
"""Narrow compatibility fix for flutter_inappwebview_android 1.1.3.
Run after pub get, before invoking Gradle. Fail if dependency layout changes.
Remove once upstream ships the AGP-compatible proguard configuration.
"""
import json
from pathlib import Path
from urllib.parse import urlparse, unquote

config = Path(".dart_tool/package_config.json").resolve()
packages = json.loads(config.read_text())["packages"]
entry = next(p for p in packages if p["name"] == "flutter_inappwebview_android")
uri = urlparse(entry["rootUri"])
if uri.scheme == "file":
    root = Path(unquote(uri.path))
elif not uri.scheme:
    root = (config.parent / unquote(uri.path)).resolve()
else:
    raise RuntimeError("Unexpected plugin URI")
gradle = root / "android" / "build.gradle"
source = gradle.read_text()
old = "getDefaultProguardFile('proguard-android.txt')"
new = "getDefaultProguardFile('proguard-android-optimize.txt')"
if old in source:
    gradle.write_text(source.replace(old, new))
elif new not in source and "proguard-android.txt" in source:
    raise RuntimeError("Unexpected ProGuard syntax; inspect plugin")
print("WebView Android Gradle compatibility checked")
