#!/bin/sh
# What is wrong with the reminders or the app lock on a phone, in one pass.
#
# Usage: adb connect <serial>   # or plug the phone in
#       tools/reminder-diagnose.sh [serial]
#
# Every check prints its raw value and a verdict. The verdicts are what
# decides which symptom you are seeing:
#   - the heads-up does not appear        -> channel importance or DND
#   - the reminder sheet never appears    -> the full-screen intent grant
#   - the reminder does not ring at all   -> the exact-alarm grant or Doze
set -u
PKG="moek.anchor.notex"
SER="${1:-}"
if [ -n "$SER" ]; then ADB="adb -s $SER"; else ADB="adb"; fi

fail=0
say()  { printf '%s\n' "$*"; }
pass() { say "  OK   $*"; }
warn() { say "  WARN $*"; fail=1; }

say "== $PKG on the device"
if ! $ADB shell pm list packages 2>/dev/null | grep -q "^package:$PKG\$"; then
  say "  not installed; nothing else to check"; exit 1
fi
say "  installed"

say "== App permission grants"
show() { # name, default-expected
  out=$($ADB shell cmd appops get "$PKG" "$1" 2>/dev/null)
  case "$out" in
    *"$2"*) pass "$1 = $out" ;;
    *) warn "$1 = $out (expected $2)" ;;
  esac
}
show POST_NOTIFICATIONS "allow"
show SCHEDULE_EXACT_ALARM "allow"
show SYSTEM_ALERT_WINDOW "allow"
show USE_FULL_SCREEN_INTENT "allow" || say "  note: USE_FULL_SCREEN_INTENT is only a named appop on Android 14+; on older builds the sheet is controlled by the alarm itself"

say "== Do Not Disturb"
zen=$($ADB shell settings get global zen_mode 2>/dev/null)
if [ "$zen" = "1" ] || [ "$zen" = "2" ]; then
  warn "DND is on (zen_mode=$zen): heads-ups are suppressed and the 60 s escalation skips the sheet"
else
  pass "DND is off (zen_mode=${zen:-unset})"
fi

say "== Channel importance (the shade card and the heads-up)"
imp=$($ADB shell dumpsys notification --noredact 2>/dev/null \
  | grep -A6 'Channel "reminders"' | grep -m1 "importance" )
case "$imp" in
  *4*|*HIGH*) pass "reminders channel $imp" ;;
  *) warn "reminders channel: ${imp:-unknown} (an importance below HIGH means no heads-up)" ;;
esac

say "== Active reminder cards"
active=$($ADB shell dumpsys notification --noredact 2>/dev/null \
  | grep -c "pkg=$PKG")
say "  $active active notification(s) for the app"

say "== Armed alarms"
alarms=$($ADB shell dumpsys alarm 2>/dev/null | grep -c "$PKG")
say "  $alarms alarm line(s) mention the app; 0 means nothing is scheduled"

say "== Reminder store (debug builds only)"
if store=$($ADB shell "run-as $PKG cat shared_prefs/reminder_alarms.xml 2>/dev/null"); then
  say "  $store"
else
  say "  no read access: the build is a release APK, so the store stays private"
fi

say
if [ "$fail" -eq 1 ]; then
  say "RESULT: at least one check is off; the WARN lines name what to fix first"
else
  say "RESULT: every grant, the channel and DND check out; the next suspect is the phone's own battery saver"
fi
exit $fail
