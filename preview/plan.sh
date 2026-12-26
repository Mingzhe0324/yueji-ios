# The parking timer with more patience: the phone draws it for the first time only a while after the app was installed.
signed
look light
clock 13
motion testParkingCard
xcrun simctl spawn "$ID" log show --last 5m --style compact --predicate 'process CONTAINS "YueJiWidgets" OR process == "liveactivitiesd"' 2>/dev/null | cut -c1-260 | tail -160 > "$OUT/activity.txt"
xcrun simctl spawn "$ID" log show --last 5m --style compact --predicate 'process == "chronod" AND eventMessage CONTAINS[c] "yueji"' 2>/dev/null | cut -c1-260 | tail -60 > "$OUT/chronod.txt"
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | tail -20 > "$OUT/reports.txt"
stamp "patient timer over"
bash preview/publish.sh
