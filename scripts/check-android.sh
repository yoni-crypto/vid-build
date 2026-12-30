#!/usr/bin/env bash
# Opens a built ClipTro on a virtual phone, uses it the way people do, and records every crash and restart.
P=com.yonicrypto.cliptro
OUT=out; mkdir -p $OUT
say() { echo "=== $*"; adb shell log -t CHECK "$*"; }
alive() { adb shell ps -A -o PID,NAME 2>/dev/null | grep -E "cliptro|libnode" | tr '\n' ';'; echo; }
crashes() { adb logcat -d -b crash,main,system -v brief 2>/dev/null | grep -cE "FATAL EXCEPTION|Force finishing activity .*cliptro|has crashed too many times|crash.*$P" ; }
shot() { adb exec-out screencap -p > $OUT/$1.png; }
top() { adb shell dumpsys activity activities | grep -m1 -E "topResumedActivity|mResumedActivity" | grep -oE "[a-z.]+/[A-Za-z.]+"; }

adb logcat -G 16M; adb logcat -c
adb shell getprop ro.build.version.release; adb shell getprop ro.product.cpu.abilist
adb install --abi arm64-v8a app.apk || adb install app.apk || exit 1
adb shell pm grant $P android.permission.POST_NOTIFICATIONS

say "first open"
adb shell am start -W -n $P/.MainActivity
sleep 12; shot 1-first; alive
say "waiting for the engine"
for i in $(seq 90); do adb shell ps -A | grep -q libnode && break; sleep 5; done
sleep 25; shot 2-ready; alive; echo "crash lines so far: $(crashes)"
adb shell dumpsys activity services $P | grep -E "ServiceRecord|isForeground|types=|startRequested|crashCount|restartCount" | head -12

say "leave and come back 4 times"
for i in 1 2 3 4; do adb shell input keyevent HOME; sleep 3; adb shell am start -W -n $P/.MainActivity | grep -E "LaunchState|TotalTime"; sleep 4; done
alive; echo "crash lines: $(crashes)"

say "the daily limit for background work runs out while ClipTro is idle in the background"
for k in media_processing_fgs_timeout_duration data_sync_fgs_timeout_duration; do adb shell device_config put activity_manager $k 15000; done
adb shell input keyevent HOME; sleep 45; alive; shot 3-after-limit; echo "crash lines: $(crashes)"

say "Android ends the engine in the background"
PID=$(adb shell pidof $P:engine); adb root > /dev/null 2>&1; sleep 4; adb wait-for-device
adb shell kill -9 $PID 2>/dev/null; sleep 30; alive; echo "crash lines: $(crashes)"

say "open again"
adb shell am start -W -n $P/.MainActivity | grep -E "LaunchState|TotalTime"
adb shell screenrecord --time-limit 25 /sdcard/open.mp4 & sleep 27; adb pull /sdcard/open.mp4 $OUT/ > /dev/null
alive; echo "crash lines: $(crashes)"; shot 4-again; echo "in front: $(top)"

say "the engine dies while ClipTro is on screen, 4 times"
adb shell screenrecord --time-limit 40 /sdcard/dies.mp4 &
for i in 1 2 3 4; do adb shell kill -9 $(adb shell pidof $P:engine) 2>/dev/null; sleep 9; alive; done
wait; adb pull /sdcard/dies.mp4 $OUT/ > /dev/null; shot 5-died; echo "in front: $(top)"

say "the page's own process dies"
adb shell ps -A -o PID,NAME | grep -i "sandboxed_process" | awk '{print $1}' | while read p; do adb shell kill -9 $p < /dev/null; done
sleep 6; shot 6-page-died; echo "in front: $(top)"; alive

echo; echo "################ exits"; adb shell dumpsys activity exit-info $P | grep -E "timestamp|process=|reason=|description" | paste - - - - | sed 's/  */ /g' | head -40
echo "################ crashes"; adb logcat -d -b crash -v brief | grep -E "FATAL|Exception|Process:|at com.yonicrypto|Caused" | cut -c1-260 | head -60
adb logcat -d -v time > $OUT/logcat.txt; gzip $OUT/logcat.txt
true
