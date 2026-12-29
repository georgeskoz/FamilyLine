#!/usr/bin/env bash
# Installs the release APK on a running emulator and checks that it opens and
# stays open. Leaves screenshots and the phone's log in ./smoke.
set -euo pipefail
app=com.familyline.app
mkdir -p smoke
adb install -r "$1"
adb logcat -c
adb shell am start -W -n "$app/.MainActivity"
sleep 25
adb exec-out screencap -p > smoke/1-start.png
adb shell pidof "$app" > /dev/null || failed="FamilyLine closed after it opened"
adb logcat -d > smoke/log.txt
if grep -qE "Firebase initialization error|FATAL EXCEPTION|Unhandled error" smoke/log.txt; then
  failed="The log shows an error"
fi
if [ -n "${failed:-}" ]; then
  echo "$failed"
  grep -E -A25 "Firebase initialization error|FATAL EXCEPTION|Unhandled error|flutter" smoke/log.txt | head -80
  exit 1
fi
echo "FamilyLine opened and stayed open"
