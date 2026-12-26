# What the drawn festivals cost while nothing happens, and the widgets on the Home Screen, with the app compiled as people get it.
signed
optimised
look light
clock 13
profile testIdleNoSky 4
profile testIdleKites 4
profile testIdleChristmas 4
profile testIdleLanterns 4
profile testIdleLamps 4
profile testIdleRaya 4
stamp "costs over"
bash preview/publish.sh
# What the widgets' own process needs in memory and time, every other second.
( for i in $(seq 1 900); do W=$(pgrep -f 'YueJiWidgets.appex/YueJiWidgets' | head -1); if [ -n "$W" ]; then echo "$(date -u +%T) pid $W rss $(ps -o rss= -p "$W" | tr -d ' ') $(footprint -p "$W" 2>/dev/null | grep -i -m1 -E 'footprint:' | tr -s ' ')"; fi; sleep 1; done > "$OUT/widgetmem.txt" 2>&1 ) &
sleep 150
SINCE=$(date '+%Y-%m-%d %H:%M:%S')
fresh
launch -previewSeed YES -previewRun 12 -previewJars YES
sleep 60
xcrun simctl spawn "$ID" log show --start "$SINCE" --style compact --predicate 'process CONTAINS "YueJiWidgets"' 2>/dev/null | grep -E "Batch|Request (began|ended)|error|fault" | cut -c1-200 > "$OUT/placeholders.txt"
xcrun simctl spawn "$ID" log show --start "$SINCE" --style compact --predicate '(process == "chronod" OR process == "runningboardd" OR process == "SpringBoard") AND eventMessage CONTAINS[c] "yueji"' 2>/dev/null | grep -i -E "bad extension|exit|terminat|crash|time.?out|kill|memory|limit|jetsam|completed precaching|fail" | cut -c1-330 | head -160 > "$OUT/chronod.txt"
stamp "placeholders over"
bash preview/publish.sh
motion testJarWidget
stamp "jar widget over"
bash preview/publish.sh
motion testWidget
xcrun simctl spawn "$ID" log show --start "$SINCE" --style compact --predicate 'process CONTAINS "YueJiWidgets"' 2>/dev/null | grep -E "Batch|Request (began|ended)|error|fault|Reload|Timeline|entries" | cut -c1-220 | tail -200 > "$OUT/timelines.txt"
stamp "widgets over"
bash preview/publish.sh
