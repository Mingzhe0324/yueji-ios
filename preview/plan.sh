# What the app puts on paper and on the Lock Screen.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
G="-previewPages YES -previewScope preview $N"
still warm 20 -previewTab 0 $N
Z=2622
for s in report1 report2 tax1 tax2 tax3 tax4; do still p_$s 7 -previewScreen x_$s $G; done
for l in zh ms; do for s in report1 report2 tax1; do still p_${s}_$l 7 -previewScreen x_$s -appLanguage $l $G; done; done
Z=1050
still p_parkcards 6 -previewScreen x_parkcards $G
still p_parkcards_zh 6 -previewScreen x_parkcards -appLanguage zh $G
look dark
still p_parkcards_dark 6 -previewScreen x_parkcards $G
look light
still p_airesult 7 -previewScreen x_airesult $G
still p_airesult_b 7 -previewScreen x_airesult -previewScroll 640 $G
still p_airesult_c 7 -previewScreen x_airesult -previewScroll 1300 $G
still p_recovery 7 -previewScreen recovery $G
stamp "paper over"
bash preview/publish.sh
motion testParkingCard
stamp "timer over"
bash preview/publish.sh
units MoneyPlanningTests InsightsTests
stamp "units over"
bash preview/publish.sh
