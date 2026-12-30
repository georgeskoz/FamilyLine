#!/usr/bin/env bash
# Installs the release APK on a running emulator and checks that it opens, stays
# open, and rings out loud for a call while closed and locked. Leaves
# screenshots and the phone's log in ./smoke.
set -euo pipefail
app=com.familyline.app
mkdir -p smoke
adb install -r "$1"
adb logcat -c
adb shell am start -W -n "$app/.MainActivity"
sleep 25
adb exec-out screencap -p > smoke/1-start.png
adb shell pidof "$app" > /dev/null || failed="FamilyLine closed after it opened"

# A call while the app is closed and the phone is locked. A pretend push stands
# in for Google's, which needs someone signed in.
sounds() {
  adb shell dumpsys audio | grep "u/pid:$uid/" | grep "state:started" | grep -q USAGE_NOTIFICATION_RINGTONE
}
within() { # seconds, command...
  for _ in $(seq "$1"); do "${@:2}" && return 0; sleep 1; done
  return 1
}
silent() { ! sounds; }
if [ -z "${failed:-}" ]; then
  adb root && adb wait-for-device
  uid=$(adb shell pm list packages -U "$app" | grep -o 'uid:[0-9]*' | cut -d: -f2)
  adb shell pm grant "$app" android.permission.POST_NOTIFICATIONS
  adb shell cmd audio set-ringer-mode NORMAL || true
  adb shell input keyevent KEYCODE_HOME
  adb shell input keyevent KEYCODE_SLEEP
  sleep 2
  adb shell "kill -9 \$(pidof $app)" || true
  sleep 1
  # Google's urgent pushes let a closed app start a service; so does this.
  adb shell cmd deviceidle tempwhitelist -d 20000 "$app"
  adb shell am broadcast -a com.google.android.c2dm.intent.RECEIVE \
    -n "$app/com.google.firebase.iid.FirebaseInstanceIdReceiver" \
    --es google.message_id test-call --es callId test-call --es callerName Grandma \
    --es type voice --es startedAt "$(date +%s)000"
  if within 15 sounds; then
    echo "The ringtone plays"
    sleep 3 # The sound starts before the ringing screen is drawn.
    adb exec-out screencap -p > smoke/2-ringing.png
    # Nobody is signed in, so the app gives the call up by itself.
    within 60 silent && echo "The ringtone stopped" || failed="The ringtone never stopped"
  else
    failed="The phone did not ring out loud"
  fi
  adb exec-out screencap -p > smoke/3-after.png
  adb shell dumpsys audio | grep "u/pid:" > smoke/audio.txt || true
  adb shell dumpsys notification --noredact | grep -A3 "$app" | head -80 > smoke/notifications.txt || true
fi
adb logcat -d > smoke/log.txt
# Only FamilyLine's own lines: other apps on the emulator crash on their own.
grep -E " flutter *:|E AndroidRuntime" smoke/log.txt > smoke/app-log.txt || true
if grep -q "Process: $app" smoke/app-log.txt; then
  failed="FamilyLine crashed"
elif grep -qE "Firebase initialization error|Unhandled error|EXCEPTION CAUGHT" smoke/app-log.txt; then
  failed="FamilyLine reported an error"
fi
head -c 20000 smoke/app-log.txt
grep FamilyLineCalls smoke/log.txt || true
if [ -n "${failed:-}" ]; then
  echo "$failed"
  exit 1
fi
echo "FamilyLine opened, stayed open and rang"
