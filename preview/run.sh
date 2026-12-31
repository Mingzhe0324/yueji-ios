#!/bin/bash
# Builds the sample app, then runs preview/plan.sh, which calls the helpers below.
set -o pipefail
OUT="$PWD/shots"; mkdir -p "$OUT"
APPID=com.yueji.personal.ledger
START=$(date +%s)
stamp() { echo "$(( $(date +%s) - START ))s $*" | tee -a "$OUT/status.txt"; }
xcodebuild -version | tr '\n' ' ' >> "$OUT/status.txt"; echo >> "$OUT/status.txt"
xcrun simctl list devices available --json > /tmp/devices.json
ID=$(python3 - <<'PY'
import json
data=json.load(open('/tmp/devices.json'))
phones=[(r,d) for r,ds in data['devices'].items() if 'iOS-26-' in r for d in ds if d.get('isAvailable') and 'iPhone' in d['name']]
phones.sort(key=lambda i:(i[1]['name']!='iPhone 17', i[0], i[1]['name']))
print(phones[0][1]['udid'])
PY
)
stamp "simulator $ID"
( xcrun simctl boot "$ID" 2>/dev/null; xcrun simctl bootstatus "$ID" -b >/dev/null 2>&1; echo booted > /tmp/booted ) &
# lab VARIANT SECONDS: the small app in preview/lab.swift, which answers one question in seconds; a plan that starts with
# `labonly` never builds YueJi itself.
labready() { mkdir -p Lab.app; cat > Lab.app/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.yueji.lab</string><key>CFBundleExecutable</key><string>Lab</string><key>CFBundleName</key><string>Lab</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.0</string><key>CFBundleVersion</key><string>1</string><key>LSRequiresIPhoneOS</key><true/>
<key>MinimumOSVersion</key><string>17.0</string><key>UIDeviceFamily</key><array><integer>1</integer></array><key>UILaunchScreen</key><dict/>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict></dict></plist>
PLIST
  xcrun -sdk iphonesimulator swiftc -parse-as-library -target arm64-apple-ios26.0-simulator -o Lab.app/Lab preview/lab.swift > lab.log 2>&1; local r=$?; grep -E 'error:' lab.log | head -40 > "$OUT/errors.txt"
  [ $r -eq 0 ] || { stamp "lab compile $r"; echo "BUILD FAILED" >> "$OUT/status.txt"; return 1; }
  codesign -s - Lab.app >/dev/null 2>&1; for i in $(seq 1 90); do [ -f /tmp/booted ] && break; sleep 2; done
  xcrun simctl install "$ID" Lab.app && stamp "lab ready"; }
lab() { [ -f /tmp/labready ] || { labready && touch /tmp/labready || return 1; }
  xcrun simctl launch --terminate-running-process "$ID" com.yueji.lab -variant "$1" >/dev/null 2>&1; sleep "${2:-6}"; xcrun simctl io "$ID" screenshot "$OUT/lab_$1.png" >/dev/null 2>&1
  sleep "${3:-6}"; sips -Z 900 -s format jpeg "$OUT/lab_$1.png" --out "$OUT/lab_$1.jpg" >/dev/null 2>&1; rm -f "$OUT/lab_$1.png"; cp /tmp/lab.txt "$OUT/lab.txt" 2>/dev/null; stamp "lab $1"; }
if grep -q '^labonly' preview/plan.sh; then labonly() { :; }; . preview/plan.sh; stamp "done"; exit 0; fi
ACTION=build; grep -q '^walk' preview/plan.sh && ACTION=build-for-testing
grep -q -E '(^|[ ;{])(gallery|motion|units|forms|profile)( |$)' preview/plan.sh && ACTION=build-for-testing
# optimised: compiled like the app people install, for measuring speed.
EXTRA=(); grep -q '^optimised' preview/plan.sh && EXTRA=(SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule ENABLE_DEBUG_DYLIB=NO)
optimised() { :; }
# signed: signed for the simulator with the app's own shared folder, so that the widgets can read what the app writes.
SIGN=(CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO)
grep -q '^signed' preview/plan.sh && SIGN=(CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= "CODE_SIGN_ENTITLEMENTS=$PWD/Signing/YueJi.entitlements")
signed() { :; }
xcodebuild $ACTION -project YueJi.xcodeproj -scheme YueJi -configuration Debug -destination "platform=iOS Simulator,id=$ID" \
  -derivedDataPath dd "${EXTRA[@]}" ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO DEBUG_INFORMATION_FORMAT=dwarf "${SIGN[@]}" > build.log 2>&1
RESULT=$?
stamp "build exit $RESULT"
grep -E '(error:|warning: unre)' build.log | sed "s#$PWD/##" | sort -u | head -80 > "$OUT/errors.txt"
grep -E 'warning:' build.log | grep -E '/YueJi/|/YueJiWidgets/' | sed "s#$PWD/##" | sort -u | head -80 > "$OUT/warnings.txt"
if [ $RESULT -ne 0 ]; then echo "BUILD FAILED" >> "$OUT/status.txt"; tail -40 build.log > "$OUT/tail.txt"; exit 0; fi
echo "BUILD OK" >> "$OUT/status.txt"
# An early word that it compiles, minutes before the first pictures.
( bash preview/publish.sh >/dev/null 2>&1 & )
APP=$(find dd/Build/Products -maxdepth 2 -name YueJi.app | head -1)
for i in $(seq 1 90); do [ -f /tmp/booted ] && break; sleep 2; done
stamp "booted"
# A fresh copy of the app: nothing saved, no permission question left on the screen.
fresh() { xcrun simctl uninstall "$ID" $APPID >/dev/null 2>&1; xcrun simctl install "$ID" "$APP"; for p in location camera photos; do xcrun simctl privacy "$ID" grant $p $APPID 2>/dev/null; done; }
fresh
xcrun simctl status_bar "$ID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
COMMON=(-appLanguage en -completedUsageGuide YES -openingAnimationEnabled NO -automaticSystemAlertsBuild65 YES -automationNotifications NO -screenshotSample YES -expense-draft-v1.new none -feedbackSounds NO)
# clock HOUR: the app's own clock reads about that hour, through its time zone; clock off: the machine's.
clock() { if [ "$1" = off ]; then unset SIMCTL_CHILD_TZ; return; fi; local o=$(( ($1 - 10#$(date -u +%H) + 36) % 24 - 12 )); if [ $o -ge 0 ]; then export SIMCTL_CHILD_TZ="Etc/GMT-$o"; else export SIMCTL_CHILD_TZ="Etc/GMT+$((-o))"; fi; stamp "clock $1 $SIMCTL_CHILD_TZ"; }
launch() { xcrun simctl launch --terminate-running-process "$ID" $APPID "${COMMON[@]}" "$@" >/dev/null 2>&1; }
jpg() { sips -Z "${2:-${Z:-1050}}" -s format jpeg -s formatOptions 72 "$1" --out "${1%.png}.jpg" >/dev/null 2>&1 && rm -f "$1"; }
# still NAME SECONDS ARGS...: launch, wait, one screenshot.
still() { local n=$1 w=$2; shift 2; launch "$@"; sleep "$w"; xcrun simctl io "$ID" screenshot "$OUT/$n.png" >/dev/null 2>&1; jpg "$OUT/$n.png"; stamp "$n"; }
# film NAME SECONDS FPS ARGS...: launch while recording, then a contact sheet of the frames.
film() { local n=$1 w=$2 f=$3; shift 3; xcrun simctl io "$ID" recordVideo --codec h264 --force "/tmp/$n.mp4" >/dev/null 2>&1 & local rec=$!; sleep 1.5; launch "$@"; sleep "$w"; kill -INT $rec; wait $rec 2>/dev/null; swift preview/sheet.swift "/tmp/$n.mp4" "$OUT/$n.jpg" "$f" "${FROM:-0}" "${TO:-99}" >> "$OUT/status.txt" 2>&1; stamp "$n film"; }
# speed NAME ARGS...: the app's own stopwatch (SpeedRun in the driver): how long the screen stands still for each tab, page and save.
speed() { local n=$1 f="" i; shift; f="$(xcrun simctl get_app_container "$ID" $APPID data 2>/dev/null)/Documents/speed.txt"; rm -f "$f"; launch -previewSpeed YES -previewBig YES -festivalThemes NO "$@"
  for i in $(seq 1 180); do sleep 2; grep -q '^done' "$f" 2>/dev/null && break; done; cp "$f" "$OUT/speed_$n.txt" 2>/dev/null; stamp "speed $n"; }
look() { xcrun simctl ui "$ID" appearance "$1"; }
size() { xcrun simctl ui "$ID" content_size "$1"; }
# phone "iPhone SE (3rd generation)": the plan goes on with another phone of the same iOS.
phone() { local runtime new; runtime=$(xcrun simctl list devices --json | python3 -c 'import json,sys
d=json.load(sys.stdin)["devices"]
print(next(r for r,l in d.items() for x in l if x["udid"]==sys.argv[1]))' "$ID")
  new=$(xcrun simctl create "Other phone" "$1" "$runtime" 2>>"$OUT/status.txt"); [ -n "$new" ] || { stamp "no $1"; return 1; }
  xcrun simctl shutdown "$ID" >/dev/null 2>&1; xcrun simctl boot "$new" >/dev/null 2>&1; xcrun simctl bootstatus "$new" -b >/dev/null 2>&1; ID=$new; fresh
  xcrun simctl status_bar "$ID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3; stamp "phone $1"; }
# walk: the app's own walkthrough test, every screen.
walk() { xcodebuild test-without-building -project YueJi.xcodeproj -scheme YueJi -destination "platform=iOS Simulator,id=$ID" -derivedDataPath dd -resultBundlePath Walk.xcresult -only-testing:YueJiUITests/UserWalkthroughTests > walk.log 2>&1; stamp "walk exit $?"
  grep -h 'WALK|' walk.log | sort -u | head -90 > "$OUT/walk.txt"; mkdir -p wk; xcrun xcresulttool export attachments --path Walk.xcresult --output-path wk >/dev/null 2>&1
  python3 - "$OUT" <<'PY'
import json,os,re,subprocess,sys
out=sys.argv[1]; m='wk/manifest.json'
for t in (json.load(open(m)) if os.path.exists(m) else []):
    for a in t.get('attachments',[]):
        s=os.path.join('wk',a.get('exportedFileName',''))
        if not s.lower().endswith(('.png','.jpg','.jpeg','.heic')): continue
        n=re.sub(r'[^A-Za-z0-9._-]+','_',os.path.splitext(a.get('suggestedHumanReadableName') or 'x')[0])[:60]
        subprocess.run(['sips','-Z','900','-s','format','jpeg','-s','formatOptions','65',s,'--out',os.path.join(out,'walk_'+n+'.jpg')],stdout=subprocess.DEVNULL)
PY
}
# gallery: the unit tests that draw single components.
gallery() { xcodebuild test-without-building -project YueJi.xcodeproj -scheme YueJi -destination "platform=iOS Simulator,id=$ID" -derivedDataPath dd -resultBundlePath Gallery.xcresult -only-testing:YueJiTests/"${1:-DesignGalleryTests}" > gallery.log 2>&1; stamp "gallery exit $?"
  grep -E "error:|Test Case .*(passed|failed)" gallery.log | sed "s#$PWD/##" | head -60 > "$OUT/gallery.txt"; mkdir -p gl; xcrun xcresulttool export attachments --path Gallery.xcresult --output-path gl >/dev/null 2>&1
  python3 - "$OUT" <<'PY'
import json,os,re,shutil,sys
out=sys.argv[1]; m='gl/manifest.json'
for t in (json.load(open(m)) if os.path.exists(m) else []):
    for a in t.get('attachments',[]):
        s=os.path.join('gl',a.get('exportedFileName',''))
        n=re.sub(r'[^A-Za-z0-9._-]+','_',os.path.splitext(a.get('suggestedHumanReadableName') or 'x')[0])[:60]
        if os.path.isfile(s): shutil.copy(s,os.path.join(out,'gallery_'+n+os.path.splitext(s)[1]))
PY
}
# units: every unit test, or only the classes named after it. forms: the entry form's UI tests.
units() { local only=(); for one in "$@"; do only+=(-only-testing:YueJiTests/$one); done; [ $# -eq 0 ] && only=(-only-testing:YueJiTests)
  xcodebuild test-without-building -project YueJi.xcodeproj -scheme YueJi -destination "platform=iOS Simulator,id=$ID" -derivedDataPath dd "${only[@]}" > units.log 2>&1; stamp "units exit $?"
  grep -E "error:|Executed [0-9]+ tests|Test Case .*failed|Test case .*failed|Restarting after" units.log | sed "s#$PWD/##" | sort -u | head -400 | cut -c1-420 > "$OUT/units.txt"; grep -E "Test Case .*passed \([0-9]{2,}\." units.log | tail -20 >> "$OUT/units.txt"; again; fresh; }
# again: the phone started afresh, so that a question a test left on the screen (notifications) does not cover the pictures.
again() { xcrun simctl shutdown "$ID" >/dev/null 2>&1; xcrun simctl boot "$ID" >/dev/null 2>&1; xcrun simctl bootstatus "$ID" -b >/dev/null 2>&1
  xcrun simctl status_bar "$ID" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3; stamp "phone started again"; }
forms() { xcodebuild test-without-building -project YueJi.xcodeproj -scheme YueJi -destination "platform=iOS Simulator,id=$ID" -derivedDataPath dd -resultBundlePath Forms.xcresult -only-testing:YueJiUITests/"${1:-TransactionFormTests}" > forms.log 2>&1; stamp "forms exit $?"
  grep -E "error:|Test Case .*(passed|failed)|Executed [0-9]+ tests" forms.log | sed "s#$PWD/##" | head -120 > "$OUT/forms.txt"; }
# motion: taps through the app with animations on while recording, then one sheet of frames per tap.
motion() { rm -f /tmp/motionapp.txt; xcrun simctl io "$ID" recordVideo --codec h264 --force /tmp/motion.mp4 > /tmp/rec.log 2>&1 & local rec=$!
  for i in $(seq 1 60); do grep -q "Recording started" /tmp/rec.log && break; sleep 0.2; done
  local t0; t0=$(python3 -c 'import time; print(time.time())')
  xcodebuild test-without-building -project YueJi.xcodeproj -scheme YueJi -destination "platform=iOS Simulator,id=$ID" -derivedDataPath dd -resultBundlePath Motion$1.xcresult -only-testing:YueJiUITests/MotionWalk${1:+/$1} > motion.log 2>&1; stamp "motion exit $?"
  kill -INT $rec; wait $rec 2>/dev/null
  # What the app itself marked, beside what the test did.
  [ -f /tmp/motionapp.txt ] && cat /tmp/motionapp.txt >> motion.log
  grep -h -E "MOTION|error:" motion.log | sort -u | head -400 >> "$OUT/motion.txt"
  xcrun swiftc -O preview/sheet.swift -o /tmp/sheet >/dev/null 2>&1
  grep -h -o 'MOTION|.*' motion.log | sort -u | while IFS='|' read -r _ name at; do
    [ -n "$at" ] || continue
    # The tap lands a moment after its mark, so the sheet starts at the first frame that changes.
    local span=1.9 fps=12 reach=7; case $name in launch) span=5 fps=6 reach=16;; newOpening) span=4 fps=9 reach=18;; newPull|newMoonTap) span=3 fps=9;; new*) span=2.4 fps=10;; entryMissing|plusTransfer) span=4 fps=12;; appOpening*) span=3.9 fps=8 reach=0.6;; appMoon*) span=4.4 fps=9 reach=0.6;; appStar*) span=7 fps=8 reach=0.6;; appMove*) span=3.6 fps=12 reach=0.6;; appCard[0-9]*) span=4.6 fps=10 reach=0.6;; appMilestone*) span=6 fps=8 reach=0.6;; appPath*|appJoin*) span=3.9 fps=12 reach=0.6;; appCards*|appRing*|appTap*|appDays*) span=5 fps=8 reach=0.6;; jarOpen) span=4 fps=12;; iconPick*) span=2 fps=15;; jarTap) span=3 fps=15;; jarAdd) span=4 fps=12 reach=12;; jarTake) span=2.6 fps=15 reach=12;; jarFull) span=8 fps=6 reach=12;; appLean*) span=9.5 fps=5 reach=0.6;; companyOpen|companyAgain) span=2.6 fps=15;; companySave) span=5 fps=9 reach=12;; companyType) span=3 fps=12;; companyIncome|companyTransfer|companyLoan) span=2.6 fps=12;; storyOpen|storyAgain|offerOpen) span=4 fps=12;; offerClose) span=2.6 fps=15;; cardWrites) span=4 fps=8;; storyShare) span=9 fps=4;; storyNext|storyBack|storySwipe*) span=2.4 fps=15;; storyPull|storyClose|storyDone|storyCardClose) span=2.6 fps=15;; story*) span=3;; saving*|savedPayment|savedConfirm) span=5 fps=8 reach=12;; esac
    read -r a b <<< "$(python3 -c "print(max(0, $at - $t0 - 0.3), max(0, $at - $t0) + $reach)")"
    echo -n "$name: " >> "$OUT/status.txt"; local keep=; case $name in app*) keep="$OUT/clip_$name"; rm -rf "$keep";; esac
    /tmp/sheet /tmp/motion.mp4 "$OUT/m_$name.jpg" "$fps" "$a" "$b" "$span" ${keep:+"$keep"} >> "$OUT/status.txt" 2>&1
  done
  rm -rf mo; mkdir -p mo; xcrun xcresulttool export attachments --path Motion$1.xcresult --output-path mo >/dev/null 2>&1
  python3 - "$OUT" <<'PY'
import json,os,re,subprocess,sys
out=sys.argv[1]; m='mo/manifest.json'
for t in (json.load(open(m)) if os.path.exists(m) else []):
    for a in t.get('attachments',[]):
        s=os.path.join('mo',a.get('exportedFileName',''))
        if not s.lower().endswith(('.png','.jpg','.jpeg','.heic')): continue
        n=re.sub(r'[^A-Za-z0-9._-]+','_',os.path.splitext(a.get('suggestedHumanReadableName') or 'x')[0])[:60]
        if n.startswith('motion_'): subprocess.run(['sips','-Z','900','-s','format','jpeg','-s','formatOptions','65',s,'--out',os.path.join(out,n+'.jpg')],stdout=subprocess.DEVNULL)
PY
  stamp "motion sheets"; }
# profile: runs a tapping test while the app's main thread is sampled every millisecond; the call tree goes to prof_NAME.txt.
profile() { sudo rm -f /tmp/prof.txt; xcodebuild test-without-building -project YueJi.xcodeproj -scheme YueJi -destination "platform=iOS Simulator,id=$ID" -derivedDataPath dd -only-testing:YueJiUITests/MotionWalk/"$1" > prof.log 2>&1 & local run=$!
  local pid=""; for i in $(seq 1 240); do grep -q "PROFILE-READY" prof.log && break; kill -0 $run 2>/dev/null || break; sleep 0.5; done
  pid=$(pgrep -f "YueJi.app/YueJi" | tail -1); echo "profile pid $pid" >> "$OUT/status.txt"
  # How busy it is, in percent of one core: three spells of four seconds, the first of them counts nothing.
  [ -n "$pid" ] && top -l 4 -s 4 -pid "$pid" -stats pid,cpu,threads,mem 2>/dev/null | grep "^$pid" | sed "s/^/$1 top /" >> "$OUT/status.txt"
  # As the superuser: without it `sample` writes an empty call graph for an app of the simulator.
  [ -n "$pid" ] && sudo sample "$pid" "${2:-30}" 1 -file /tmp/prof.txt > /tmp/prof.err 2>&1; tail -3 /tmp/prof.err >> "$OUT/status.txt"
  wait $run; stamp "profile exit $?"
  sudo chmod a+r /tmp/prof.txt 2>/dev/null
  grep -h -E "PROFILE|error:" prof.log | sort -u | head -60 >> "$OUT/motion.txt"
  if [ -f /tmp/prof.txt ]; then python3 preview/tree.py /tmp/prof.txt > "$OUT/prof_$1.txt" 2>&1; head -c 6000 /tmp/prof.txt > "$OUT/prof_$1.head.txt"; fi
  # Second way, when the first one stays empty: Instruments' Time Profiler, read back as text.
  if [ "$(wc -l < "$OUT/prof_$1.txt" 2>/dev/null || echo 0)" -lt 20 ]; then
    xcodebuild test-without-building -project YueJi.xcodeproj -scheme YueJi -destination "platform=iOS Simulator,id=$ID" -derivedDataPath dd -only-testing:YueJiUITests/MotionWalk/"$1" > prof.log 2>&1 & run=$!
    for i in $(seq 1 240); do grep -q "PROFILE-READY" prof.log && break; kill -0 $run 2>/dev/null || break; sleep 0.5; done
    pid=$(pgrep -f "YueJi.app/YueJi" | tail -1); rm -rf /tmp/prof.trace
    [ -n "$pid" ] && xcrun xctrace record --template 'Time Profiler' --attach "$pid" --time-limit "${2:-30}s" --output /tmp/prof.trace > /tmp/prof.err 2>&1; tail -3 /tmp/prof.err >> "$OUT/status.txt"
    wait $run
    xcrun xctrace export --input /tmp/prof.trace --xpath '/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]' > /tmp/prof.xml 2>> /tmp/prof.err
    python3 preview/trace.py /tmp/prof.xml > "$OUT/prof_$1.txt" 2>&1
  fi
  stamp "profile tree"; }
crashes() { ls ~/Library/Logs/DiagnosticReports/ 2>/dev/null | grep -i yueji | head; }
source preview/plan.sh
crashes > "$OUT/crashes.txt"
for f in $(ls ~/Library/Logs/DiagnosticReports/*.ips 2>/dev/null | grep -i yueji | head -3); do head -c 6000 "$f" > "$OUT/$(basename "$f").txt"; done
stamp done
