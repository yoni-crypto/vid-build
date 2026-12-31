#!/usr/bin/env bash
# Opens the app again and again on a virtual phone, takes its parts away, and says what a person would see.
P=com.yonicrypto.cliptro
OUT=out; mkdir -p $OUT
say() { echo; echo "=== $*"; adb shell log -t CHECK "'${*//\'/}'"; }
shot() { adb exec-out screencap -p > $OUT/$1.png; }
top() { adb shell dumpsys activity activities | grep -m1 -E "topResumedActivity|mResumedActivity" | grep -oE "[a-z.]+/[A-Za-z.]+"; }
open() { adb shell am start -W -n $P/.MainActivity --ez test true | grep -E "LaunchState|TotalTime|Activity:" | tr '\n' ' '; echo; }
notes() { adb logcat -d -s ClipTro:I -v time | grep -oE "[0-9:.]+ .*ClipTro *\( *[0-9]+\): .*" | sed 's/I\/ClipTro *( *\([0-9]*\)): /\1 /' | tail -${1:-12}; }
# Waits for one more line of a kind than there was before.
count() { adb logcat -d -s ClipTro:I | grep -c ": $1"; }
until_more() { local want=$(($2 + 1)) n; for n in $(seq ${3:-60}); do [ "$(count "$1")" -ge "$want" ] && { echo "$1 after ${n}s"; return 0; }; sleep 1; done; echo "!! no '$1' within ${3:-60}s"; return 1; }
service() { adb shell dumpsys activity services $P/.EngineService | grep -oE "isForeground=[a-z]+|startRequested=[a-z]+" | sort -u | tr '\n' ' '; echo; }
engine() { adb shell pidof $P:engine; }

adb logcat -G 16M; adb root; sleep 5; adb wait-for-device; adb logcat -c
echo "Android $(adb shell getprop ro.build.version.release)"
adb install --abi arm64-v8a app.apk || exit 1
# These virtual phones run ARM programs through a translator that looks for libraries only in its own folder.
adb shell setenforce 0
LIB=$(adb shell pm path $P | head -1 | sed 's/package://; s#/base.apk##' | tr -d '\r')/lib/arm64
adb shell "mkdir -p /data/local/arm64 && cp -a /system/lib64/arm64/. /data/local/arm64/ && cp $LIB/*.so /data/local/arm64/ && chmod -R 755 /data/local/arm64 && mount -o bind /data/local/arm64 /system/lib64/arm64" && echo "libraries in place"

say "first open, with only 25 s of background time allowed a day"
for k in media_processing_fgs_timeout_duration data_sync_fgs_timeout_duration; do adb shell device_config put activity_manager $k 25000; done
S=$(count shown); open; sleep 9; shot 1-first; service
adb shell input keyevent HOME; sleep 45; echo "after leaving it for 45 s: $(engine) / $(service)"
open; until_more shown $S 420; shot 2-home; sleep 3; shot 2-home-later; notes
sleep 40; echo "idle on screen: $(service)"

say "close and open 4 times"
for i in 1 2 3 4; do
  adb shell am force-stop $P; sleep 2; S=$(count shown)
  adb shell screenrecord --time-limit 20 --bit-rate 8000000 /sdcard/open$i.mp4 & sleep 2
  open; until_more shown $S 40; wait; adb pull /sdcard/open$i.mp4 $OUT/ > /dev/null
done
notes 16; shot 3-open

say "leave and come back 5 times"
for i in 1 2 3 4 5; do adb shell input keyevent HOME; sleep 2; open; sleep 2; done; notes 4; shot 4-back

say "idle in the background past the daily limit"
adb shell input keyevent HOME; sleep 60; echo "engine: $(engine) $(service)"; open; sleep 5; shot 5-after-idle; echo "in front: $(top)"

say "the engine is ended while ClipTro is on screen, 3 times"
adb shell screenrecord --time-limit 45 --bit-rate 8000000 /sdcard/lost.mp4 &
for i in 1 2 3; do B=$(count "engine back"); adb shell kill -9 $(engine); until_more "engine back" $B 25; sleep 3; done
wait; adb pull /sdcard/lost.mp4 $OUT/ > /dev/null; shot 6-engine; echo "in front: $(top)"; notes 8

say "the engine is ended in the background, then ClipTro is opened"
adb shell input keyevent HOME; sleep 3; B=$(count "engine back"); adb shell kill -9 $(engine); sleep 15; echo "engine while away: '$(engine)'"
open; until_more "engine back" $B 40; shot 7-engine-away

say "the page's own process ends"
S=$(count shown); for p in $(adb shell ps -A -o PID,NAME | grep sandboxed_process | awk '{print $1}'); do adb shell kill -9 $p; done
until_more shown $S 40; sleep 1; shot 8-page; echo "in front: $(top)"; notes 5

say "text size, dark mode and turning, without starting over"
A=$(adb shell pidof $P); S=$(count slides)
adb shell settings put system font_scale 1.3; sleep 2; adb shell cmd uimode night no; sleep 2; adb shell settings put system accelerometer_rotation 0; adb shell settings put system user_rotation 1; sleep 4; shot 9-turned
adb shell settings put system user_rotation 0; adb shell settings put system font_scale 1.0; sleep 3; echo "same process: $A = $(adb shell pidof $P)"; shot 10-back

say "an update goes on after ClipTro is allowed to install"
D=/data/data/$P/cache/update; U=$(adb shell stat -c %U /data/data/$P | tr -d '\r')
adb shell am force-stop $P; adb shell appops set $P REQUEST_INSTALL_PACKAGES deny
adb push app.apk /data/local/tmp/u.apk > /dev/null; adb shell "mkdir -p $D && mv /data/local/tmp/u.apk $D/ClipTro-update.apk && touch $D/waiting && chown -R $U:$U $D && restorecon -R $D"
open; sleep 4; echo "not allowed yet, in front: $(top), waiting: $(adb shell ls $D | tr '\n' ' ')"
adb shell input keyevent HOME; sleep 1; adb shell appops set $P REQUEST_INSTALL_PACKAGES allow; sleep 2
open; sleep 6; echo "allowed, in front: $(top), left: $(adb shell ls $D | tr '\n' ' ')"; shot 11-update; adb shell input keyevent BACK; sleep 1

echo; echo "################ windows of Android's own that opened over it"; adb logcat -d | grep -c "GrantPermissionsActivity"
echo "################ exits"; adb shell dumpsys activity exit-info $P | grep -oE "process=[a-z.:]+|reason=[0-9]+ \([A-Z_ ]+\)|description=.*" | paste - - - | head -30
echo "################ crashes"; adb logcat -d -b crash -v brief | grep -E "FATAL|Exception|Process:|at com.yonicrypto|Caused" | cut -c1-260 | head -40
adb logcat -d | grep -E "FGS Crashed|timed out: ServiceRecord|has died|Scheduling restart" | grep cliptro | cut -c1-220 | head -30
adb logcat -d -v time > $OUT/logcat.txt; gzip $OUT/logcat.txt
true
