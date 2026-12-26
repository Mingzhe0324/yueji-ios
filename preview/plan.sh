# The celebration card with its own window of sky at four hours, in the dark, in large text and on the small phone; the solid
# notice; research on one company and two; the pages where something is ticked; and the words the phone itself says.
look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+ -moon.greeted.v1 YES -openingAnimationEnabled NO"
G="-previewPages YES -previewScope preview -previewStill YES $N"
for l in zh-Hans en ms; do echo "== $l"; plutil -p "$APP/$l.lproj/InfoPlist.strings"; plutil -p "$APP/$l.lproj/Localizable.strings" | grep -E "Apple Pay|YueJi|月记" | head -6; done > "$OUT/said.txt" 2>&1
still warm 20 -previewTab 0 $N
film c_day13 6 6 -previewScreen daycard -previewRun 15 $N
for s in 4 5; do still c_day13_$s $s -previewScreen daycard -previewRun 15 $N; done
film c_goal 6 6 -previewScreen cheer $N
still c_goal_4 4 -previewScreen cheer $N
for h in 7 18 22; do clock $h; still c_day${h}_4 4 -previewScreen daycard -previewRun 3 $N; still c_day${h}_5 5 -previewScreen daycard -previewRun 3 $N; done
clock 13
look dark
for s in 4 5; do still c_daydark_$s $s -previewScreen daycard -previewRun 15 $N; done
look light
stamp "cards over"
bash preview/publish.sh
motion testSaveStar
stamp "saving over"
bash preview/publish.sh
motion testIconHold
stamp "held over"
bash preview/publish.sh
for s in aicompare airesult; do still e_$s 7 -previewScreen x_$s $G; done
still e_aicompare_b 7 -previewScreen x_aicompare -previewScroll 640 $G
still e_aicompare_c 7 -previewScreen x_aicompare -previewScroll 1300 $G
still e_airesult_b 7 -previewScreen x_airesult -previewScroll 700 $G
for s in photo receiptcompare openprices stockimport correct; do still e_$s 7 -previewScreen x_$s $G; done
still e_shortcuts 7 -previewScreen shortcuts $G
for s in stockcompare stockhistory shopping trippick settle noticerefund screenshots; do still e_$s 7 -previewScreen $s $G; done
for l in zh ms; do still e${l}_aicompare 7 -previewScreen x_aicompare -appLanguage $l $G; still e${l}_airesult_b 7 -previewScreen x_airesult -previewScroll 700 -appLanguage $l $G; still c${l}_day 5 -previewScreen daycard -previewRun 15 -appLanguage $l $N; done
size accessibility-extra-large
still c_daybig_5 5 -previewScreen daycard -previewRun 15 $N
still c_goalbig_4 4 -previewScreen cheer $N
size large
stamp "ticks over"
bash preview/publish.sh
units DailyStarsTests MoneyPlanningTests DesignTests
stamp "their units over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still s_warm 25 -previewTab 0 $N
for s in 4 5; do still s_day_$s $s -previewScreen daycard -previewRun 15 $N; done
still s_goal 4 -previewScreen cheer $N
still s_aicompare 7 -previewScreen x_aicompare $G
stamp "small over"
bash preview/publish.sh
