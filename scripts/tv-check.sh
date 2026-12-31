#!/bin/bash
# Opens titles in the real Nuvio on an Android TV emulator, the two ways the app does, and shows what came up.
mkdir -p build/tv
look() { # name: a picture into the log, and the words on screen
  adb exec-out screencap -p > "build/tv/$1.png"
  convert "build/tv/$1.png" -resize 720x -quality 45 "build/tv/$1.jpg"
  data=$(base64 -w0 "build/tv/$1.jpg"); n=$(( (${#data} + 3999) / 4000 ))
  for i in $(seq 1 $n); do echo "SCREEN $1 $i/$n ${data:$(( (i - 1) * 4000 )):4000}"; done
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1
  words=$(adb shell cat /sdcard/ui.xml | grep -oE '(text|content-desc)="[^"]+"' | cut -d'"' -f2 | paste -sd'|')
  echo "TV $1: $(echo "$words" | cut -c1-600)"
  echo "TV $1 activity: $(adb shell dumpsys activity activities | grep -m1 -oE 'ResumedActivity.*' | cut -c1-140)"
}
key() { adb shell input keyevent "$1"; }

adb shell input keyevent 224
adb shell monkey -p "$1" -c android.intent.category.LEANBACK_LAUNCHER 1 > /dev/null 2>&1
sleep 25; look 1-first
# Past the welcome screens: OK on whatever is focused, down first where there's a choice.
for step in 2 3 4 5; do
  case "$words" in *ithout*ccount*|*kip*|*ontinue*) key 20; key 20; key 20;; esac
  key 23; sleep 8; look "$step-setup"
done

# Pairing's way: the link, then OK.
adb shell am start -a android.intent.action.VIEW -d nuvio://movie/tt0133093
for wait in 3 5; do sleep "$wait"; look "6-link-after-$wait"; done
key 23; sleep 8; look 7-pressed-play
key 4; sleep 2
adb shell am start -a android.intent.action.VIEW -d nuvio://series/tt0903747
sleep 5; look 8-series; key 23; sleep 8; look 9-series-play

# USB debugging's way, with the app's own code.
for title in movie series; do
  TV_PORT=5555 TV_KEY="$HOME/.android/adbkey" TV_TITLE=$title swift test --skip-build --filter LiveTVTests 2>&1 | grep -E 'LIVE|error|Executed|skipped'
  sleep 10; look "A-debugging-$title"
done
