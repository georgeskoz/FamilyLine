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
# Only FamilyLine's own lines: other apps on the emulator crash on their own.
grep -E " flutter *:|E AndroidRuntime" smoke/log.txt > smoke/app-log.txt || true
if grep -q "Process: $app" smoke/app-log.txt; then
  failed="FamilyLine crashed"
elif grep -qE "Firebase initialization error|Unhandled error|EXCEPTION CAUGHT" smoke/app-log.txt; then
  failed="FamilyLine reported an error"
fi
head -c 20000 smoke/app-log.txt
if [ -n "${failed:-}" ]; then
  echo "$failed"
  exit 1
fi
echo "FamilyLine opened and stayed open"
