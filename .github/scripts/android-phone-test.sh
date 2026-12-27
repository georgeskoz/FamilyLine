#!/usr/bin/env bash
# Opens the app, then checks that a call rings while the app is closed and the
# phone is locked. A pretend push stands in for Firebase's.
set -euo pipefail
app=com.ezetech.familyline
out=phone-test
mkdir -p "$out"

finish() {
  adb logcat -d > "$out/log.txt" || true
  adb shell dumpsys window > "$out/window.txt" || true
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
no_crash() {
  ! adb logcat -d -b crash | grep -q "$app" || fail 'The app crashed'
  ! adb logcat -d | grep -q "ANR in $app" || fail 'The app stopped responding'
}
tap() { # accessibility label
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null
  spot=$(adb shell cat /sdcard/ui.xml | grep -o "content-desc=\"$1\"[^>]*bounds=\"[^\"]*\"" | grep -o '\[[0-9,]*\]\[[0-9,]*\]' | head -1 | tr '][,' '   ')
  [ -n "$spot" ] || fail "No $1 button"
  read -r x1 y1 x2 y2 <<< "$spot"
  spot="$(((x1 + x2) / 2)) $(((y1 + y2) / 2))"
  adb shell input tap $spot
}
push_call() { # call id, type
  # Firebase's urgent pushes let a closed app start a service; so does this.
  adb shell cmd deviceidle tempwhitelist -d 20000 "$app" > /dev/null
  adb shell am broadcast -a com.google.android.c2dm.intent.RECEIVE \
    -n "$app/com.google.firebase.iid.FirebaseInstanceIdReceiver" \
    --es google.message_id "$1" --es callId "$1" --es callerName Grandma \
    --es type "$2" --es startedAt "$(date +%s)000" > /dev/null
}
lock() {
  adb shell input keyevent KEYCODE_HOME
  sleep 1
  adb shell input keyevent KEYCODE_SLEEP
  sleep 2
}
close_and_lock() {
  lock
  # What Android does to an app it needs the memory of.
  adb shell 'kill -9 $(pidof '"$app"')' || true
  sleep 1
  ! adb shell pidof "$app" || fail 'The app did not close'
}

adb root && adb wait-for-device
adb install -r apps/mobile/build/app/outputs/flutter-apk/app-release.apk
adb shell pm grant "$app" android.permission.POST_NOTIFICATIONS
# The simulated phone is slow to start, and its own "not responding" notices
# would cover the app. A crash of ours is still caught by no_crash.
adb shell settings put global hide_error_dialogs 1
adb logcat -c

echo '== Opening the app'
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
sleep 20
adb shell am force-stop com.google.android.apps.nexuslauncher
sleep 5
adb shell am start -W -n "$app/.MainActivity" > /dev/null
wait_for 40 'the app on screen' focused "$app"
sleep 12
shot 1-opened
no_crash

echo '== A call while closed and locked, declined'
adb shell locksettings set-pin 1234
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

echo '== A call while locked with the app in the background, answered'
adb shell am start -n "$app/.MainActivity" > /dev/null
sleep 12
lock
push_call call-three voice
wait_for 8 'the call over the lock screen' focused IncomingCallActivity
# Nobody is signed in here, so the app gives the call up after 10 seconds:
# press Answer where it was last time instead of looking for it.
adb shell input tap $spot
wait_for 8 'the app over the lock screen' focused MainActivity
shot 5-answered-from-background
wait_for 20 'the lock screen to return when the call is over' not_focused MainActivity
no_crash
echo 'All good.'
