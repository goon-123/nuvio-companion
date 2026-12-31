#!/bin/bash
# Opens titles in the real Nuvio on an Android TV emulator, the two ways the app does, and shows what came up.
mkdir -p build/tv
app=$1
look() { # name: a picture into the log, and the words on screen
  timeout 20 adb shell true || { adb kill-server; sleep 3; timeout 60 adb wait-for-device; }
  if ! timeout 20 adb shell true; then
    echo "The emulator is gone, before $1"; tail -60 emulator.log; free -m; df -h /; sudo dmesg | tail -5; exit 1
  fi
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
for step in 1 2; do
  case "$words" in *ithout*ccount*|*kip*|*ontinue*) key 20; key 20; key 20;; esac
  key 23; sleep 8; look "2-setup-$step"
done

# An addon with one stream for one movie, so there's something to play.
adb shell am start -a android.intent.action.VIEW -d "nuvio://raw.githubusercontent.com/$GITHUB_REPOSITORY/${GITHUB_REF_NAME}/Tests/TVAddon/manifest.json"
sleep 10; look 3-addon

playing() { # what Android says is playing, and whether the clip was fetched
  echo "TV $1 player: $(adb shell dumpsys media_session | grep -oE 'state=PlaybackState \{state=[A-Z_]*\(?[0-9]+\)?, position=[0-9]+' | paste -sd' ')"
  echo "TV $1 clip requests: $(grep -c clip.mp4 build/tv/web.log)"
}
pair() { # name: the link, then OK after the app's 5 seconds
  adb shell am force-stop "$app"; adb shell input keyevent 3; sleep 2; : > build/tv/web.log
  adb shell am start -a android.intent.action.VIEW -d nuvio://movie/tt0133093 > /dev/null
  sleep 5; look "$1-page"; key 23; sleep 12; look "$1-pressed"; playing "$1"
}
debugging() { # name title: the app's own code
  adb shell am force-stop "$app"; sleep 2; : > build/tv/web.log
  TV_PORT=5555 TV_KEY="$HOME/.android/adbkey" TV_TITLE=$2 swift test --skip-build --filter LiveTVTests 2>&1 | grep -E 'LIVE|error|Executed'
  sleep 14; look "$1-$2"; playing "$1-$2"
}

pair 4-manual
debugging 5-manual movie

# Auto Stream Selection: Auto-play first source, written where Nuvio keeps its settings.
adb root; sleep 4; timeout 60 adb wait-for-device
adb shell am force-stop "$app"
store="/data/data/$app/files/datastore/player_settings.preferences_pb"
adb pull "$store" build/tv/settings > /dev/null || : > build/tv/settings
python3 -c "
key, value = b'stream_auto_play_mode', b'FIRST_STREAM'
text = b'\x2a' + bytes([len(value)]) + value
entry = b'\x0a' + bytes([len(key)]) + key + b'\x12' + bytes([len(text)]) + text
open('build/tv/settings', 'ab').write(b'\x0a' + bytes([len(entry)]) + entry)"
adb push build/tv/settings "$store" > /dev/null
adb shell "chown \$(stat -c %u:%g /data/data/$app/files/datastore) $store; restorecon $store; ls -l $store"

pair 6-auto
debugging 7-auto movie
debugging 8-auto series
