# What iPhone answers when the icon is changed several times, before and after the phone was restarted.
look light
clock 13
motion testIconAgain
LOGGED='eventMessage CONTAINS[c] "iconalert" OR eventMessage CONTAINS[c] "alternate icon" OR eventMessage CONTAINS[c] "alternateIcon" OR eventMessage CONTAINS[c] "LSIcon"'
xcrun simctl spawn "$ID" log show --last 6m --style compact --predicate "$LOGGED" 2>/dev/null | cut -c1-420 | tail -80 > "$OUT/iconlog1.txt"
bash preview/publish.sh
xcrun simctl shutdown "$ID" >/dev/null 2>&1; xcrun simctl boot "$ID" >/dev/null 2>&1; xcrun simctl bootstatus "$ID" -b >/dev/null 2>&1; stamp "restarted"
motion testIconAgain
xcrun simctl spawn "$ID" log show --last 6m --style compact --predicate "$LOGGED" 2>/dev/null | cut -c1-420 | tail -80 > "$OUT/iconlog2.txt"
stamp "probe over"
bash preview/publish.sh
