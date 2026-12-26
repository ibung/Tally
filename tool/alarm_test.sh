#!/usr/bin/env bash
# Uji pengingat terjadwal di emulator (sementara): pasang pengaturan, tutup aplikasi, tunggu.
P=com.example.tally.rel
F=/data/data/$P/shared_prefs/FlutterSharedPreferences.xml
adb root; sleep 3; adb wait-for-device
adb shell cmd alarm set-timezone Asia/Jakarta
adb install -r -g "$1" || exit 1
adb shell monkey -p $P -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 15
adb shell am force-stop $P

# $1 nama, $2 menit ke depan, $3 cara menunggu: kill | doze | open
run() {
  local now at own shown=""
  now=$(adb shell date +%s | tr -d '\r'); at=$(( (now / 60 + $2) * 60 ))
  local hm; hm=$(TZ=Asia/Jakarta date -d "@$at" +%H:%M)
  adb shell am force-stop $P; adb shell cmd notification snooze x >/dev/null 2>&1
  cat > prefs.xml <<XML
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <boolean name="flutter.reminder_enabled" value="true" />
    <boolean name="flutter.reminder_skip_if_recorded" value="true" />
    <string name="flutter.reminder_times">VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu![&quot;$hm&quot;]</string>
</map>
XML
  own=$(adb shell stat -c %u /data/data/$P | tr -d '\r')
  adb push prefs.xml $F >/dev/null
  adb shell "chown $own:$own $F; chmod 660 $F; restorecon $F"
  adb shell am start -n $P/com.example.tally.MainActivity >/dev/null; sleep 12
  echo "=== $1: dipasang $hm"
  adb shell dumpsys alarm | grep -A4 "Alarm{.*$P" | grep -E "origWhen|window|exactAllow|policyWhen" | head -4
  adb shell input keyevent HOME; sleep 2
  [ "$3" = open ] || adb shell am kill $P
  if [ "$3" = doze ]; then adb shell dumpsys battery unplug >/dev/null; adb shell input keyevent SLEEP; adb shell dumpsys deviceidle force-idle; fi
  for _ in $(seq 1 400); do
    now=$(adb shell date +%s | tr -d '\r')
    if adb shell dumpsys notification --noredact | grep -A3 "NotificationRecord.*$P" | grep -q record_reminder; then shown=$((now - at)); break; fi
    if [ "$3" = reopen ] && [ $((now - at)) -ge 15 ]; then adb shell am start -n $P/com.example.tally.MainActivity >/dev/null; fi
    [ $((now - at)) -gt 240 ] && break
    sleep 4
  done
  if [ -n "$shown" ]; then echo "HASIL $1: MUNCUL, selisih ${shown} detik"; else echo "HASIL $1: TIDAK MUNCUL sampai 4 menit lewat"; fi
  adb shell dumpsys deviceidle unforce >/dev/null; adb shell dumpsys battery reset; adb shell input keyevent WAKEUP
}
adb logcat -c
run "aplikasi ditutup" 3 kill
run "aplikasi di latar" 3 open
run "HP tidur (doze)" 3 doze
run "jadwal agak jauh" 8 kill
run "aplikasi dibuka lagi setelah jamnya" 5 reopen
adb logcat -d | grep -iE "ScheduledNotif|FLTLocal|AndroidRuntime|Pengingat gagal|flutter *:" | tail -30
