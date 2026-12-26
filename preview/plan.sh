# The parking timer when the paid time runs out, and a long name on the Lock Screen.
signed
look light
clock 13
SINCE=$(date '+%Y-%m-%d %H:%M:%S')
motion testParkingOver
xcrun simctl spawn "$ID" log show --start "$SINCE" --style compact --predicate '(process == "liveactivitiesd" OR process == "chronod" OR process CONTAINS "YueJi") AND (eventMessage CONTAINS[c] "yueji" OR eventMessage CONTAINS[c] "ParkingActivity" OR eventMessage CONTAINS[c] "stale")' 2>/dev/null | grep -i -E "stale|error|fail|dismiss|end|invalid|request|render" | cut -c1-300 | tail -160 > "$OUT/activity.txt"
stamp "time is up over"
bash preview/publish.sh
motion testParkingStates
stamp "timer states over"
bash preview/publish.sh
