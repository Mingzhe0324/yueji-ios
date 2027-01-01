# 3.7.0: the budget that goes on, figures that add up, several entries at once.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still b_sum 18 -previewScreen sumentry $N
still b_sumlong 12 -previewScreen sumentry -previewTyped "3*14.50+128.90+7.20" $N
still b_sumleft 12 -previewScreen sumentry -previewLeave YES $N
still b_sumtransfer 12 -previewScreen sumtransfer $N
for p in select selectticked withoutticked; do still b_$p 8 -previewScreen $p $N; done
still b_tab0 8 -previewTab 0 $N
for y in 350 600; do still b_tab0_$y 8 -previewTab 0 -previewScroll $y $N; done
for y in 600 1100 5000; do still b_accountspage_$y 8 -previewScreen accountspage -previewScroll $y $N; done
still b_about 8 -previewScreen about $N
stamp "light over"
