# 3.5.0 with one clear grey: tabs and pages in light, dark, large text and on the small iPhone.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still e_tab0 16 -previewTab 0 $N
for t in 1 6 5 3; do still e_tab$t 8 -previewTab $t $N; done
still e_tab0b 7 -previewTab 0 -previewScroll 600 $N
still e_tab5b 7 -previewTab 5 -previewScroll 600 $N
for p in detail entrynew inbox tax prices priceitem incomepage bills; do still e_$p 7 -previewScreen $p $N; done
stamp "ink light over"
bash preview/publish.sh
look dark
clock 21
for t in 0 1 6 5 3; do still ed_tab$t 8 -previewTab $t $N; done
for p in inbox tax settings detail entrynew account; do still ed_$p 7 -previewScreen $p $N; done
stamp "ink dark over"
bash preview/publish.sh
look light
clock 13
for p in billpage chong claimpage fuel challenges forecast review savings shopping trip health networth notice settle goal rates; do still e_$p 7 -previewScreen $p $N; done
size accessibility-extra-large
for t in 0 1 6 5 3; do still ex_tab$t 8 -previewTab $t $N; done
for p in inbox tax warranties; do still ex_$p 7 -previewScreen $p $N; done
size large
stamp "ink looks over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still es_warm 20 -previewTab 0 $N
for t in 0 1 6 5 3; do still es_tab$t 8 -previewTab $t $N; done
for p in inbox tax warranties; do still es_$p 7 -previewScreen $p $N; done
stamp "ink small over"
