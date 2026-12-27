#!/usr/bin/env bash
# Opens the app, then checks that a call rings while the app is closed and the
# phone is locked. A pretend push stands in for Firebase's.
set -euo pipefail
app=com.ezetech.familyline
out=phone-test
mkdir -p "$out"

finish() {
  adb logcat -d > "$out/log.txt" || true
}
trap finish EXIT

shot() { adb exec-out screencap -p > "$out/$1.png"; }
fail() { echo "::error::$1"; shot failed; adb shell dumpsys notification --noredact > "$out/notifications.txt" || true; exit 1; }
wait_for() { # seconds, what, command...
  local tries=$1 what=$2; shift 2
  for _ in $(seq "$tries"); do "$@" && return 0; sleep 1; done
  fail "Never happened: $what"
}
focused() { adb shell dumpsys window | grep mCurrentFocus | grep -q "$1"; }
not_focused() { ! focused "$1"; }
ringing() { adb shell dumpsys notification --noredact | grep "NotificationRecord" | grep "$app" | grep -q incoming_calls; }
silent() { ! ringing; }
no_crash() { ! adb logcat -d -b crash | grep -q "$app" || fail 'The app crashed'; }
tap() { # accessibility label
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null
  local spot
  spot=$(adb shell cat /sdcard/ui.xml | grep -o "content-desc=\"$1\"[^>]*bounds=\"[^\"]*\"" | grep -o '\[[0-9,]*\]\[[0-9,]*\]' | head -1 | tr '][,' '   ')
  [ -n "$spot" ] || fail "No $1 button"
  read -r x1 y1 x2 y2 <<< "$spot"
  adb shell input tap $(((x1 + x2) / 2)) $(((y1 + y2) / 2))
}
push_call() { # call id, type
  # Firebase's urgent pushes let a closed app start a service; so does this.
  adb shell cmd deviceidle tempwhitelist -d 20000 "$app" > /dev/null
  adb shell am broadcast -a com.google.android.c2dm.intent.RECEIVE \
    -n "$app/com.google.firebase.iid.FirebaseInstanceIdReceiver" \
    --es google.message_id "$1" --es callId "$1" --es callerName Grandma \
    --es type "$2" --es startedAt "$(date +%s)000" > /dev/null
}
close_and_lock() {
  adb shell input keyevent KEYCODE_HOME
  sleep 2
  adb shell am kill "$app"
  adb shell input keyevent KEYCODE_SLEEP
  sleep 2
  ! adb shell pidof "$app" || echo 'Note: the app was still running.'
}

adb root && adb wait-for-device
adb shell locksettings set-pin 1234
adb install -r apps/mobile/build/app/outputs/flutter-apk/app-release.apk
adb shell pm grant "$app" android.permission.POST_NOTIFICATIONS
adb logcat -c

echo '== Opening the app'
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb shell input text 1234 && adb shell input keyevent KEYCODE_ENTER
sleep 2
adb shell monkey -p "$app" -c android.intent.category.LAUNCHER 1 > /dev/null
wait_for 40 'the app on screen' focused "$app"
sleep 12
shot 1-opened
no_crash

echo '== A call while closed and locked, declined'
close_and_lock
push_call call-one voice
wait_for 15 'the call ringing' ringing
wait_for 15 'the call over the lock screen' focused IncomingCallActivity
sleep 1
shot 2-ringing-locked
adb shell dumpsys activity services "$app" | grep -E 'isForeground|foregroundServiceType|types=' | tee "$out/service.txt" || true
tap Decline
wait_for 10 'the ringing to stop' silent
wait_for 10 'the call screen to close' not_focused IncomingCallActivity
no_crash

echo '== The same call must not ring twice'
push_call call-one voice
sleep 4
silent || fail 'A declined call rang again'

echo '== A video call while closed and locked, answered'
close_and_lock
push_call call-two video
wait_for 15 'the call over the lock screen' focused IncomingCallActivity
sleep 1
shot 3-video-ringing
tap Answer
wait_for 20 'the app over the lock screen' focused MainActivity
wait_for 10 'the ringing to stop' silent
sleep 6
shot 4-answered
no_crash
echo 'All good.'
