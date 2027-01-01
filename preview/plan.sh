# What every tab and main page looks like now, before the next round of design.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
for y in 0 400 800 1200 1700 2300; do still s_over_$y 8 -previewTab 0 -previewScroll $y $N; done
for y in 0 500; do still s_ledger_$y 8 -previewTab 1 -previewScroll $y $N; done
for y in 0 500 1000; do still s_tools_$y 8 -previewTab 6 -previewScroll $y $N; done
for y in 0 500; do still s_acc_$y 8 -previewTab 5 -previewScroll $y $N; done
for y in 0 500; do still s_friends_$y 8 -previewTab 3 -previewScroll $y $N; done
bash preview/publish.sh
for p in review months year savings bills budgetsaved health networth forecast settings account detail friend car fuel shopping travel categories challenges claims income invest parking; do still s_$p 8 -previewScreen $p $N; done
stamp "survey over"
