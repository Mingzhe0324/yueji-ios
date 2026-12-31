# 3.5.0, clearer everywhere: the tabs, then the pages with new buttons, dark, large text and the small iPhone.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still c_tab0 16 -previewTab 0 $N
for t in 1 6 5 3; do still c_tab$t 8 -previewTab $t $N; done
still c_entry 8 -previewScreen entrynew $N
still c_detail 8 -previewScreen detail $N
still c_tab0b 7 -previewTab 0 -previewScroll 600 $N
still c_tab6b 7 -previewTab 6 -previewScroll 600 $N
stamp "clear tabs over"
bash preview/publish.sh
for p in inbox chargewatch pricealerts prices shops tax warranties categories duplicates settings account bills incomepage priceitem; do still c_$p 7 -previewScreen $p $N; done
stamp "clear buttons over"
bash preview/publish.sh
look dark
clock 21
for t in 0 1 6 5 3; do still d_tab$t 8 -previewTab $t $N; done
for p in inbox tax settings detail entrynew; do still d_$p 7 -previewScreen $p $N; done
look light
clock 13
size accessibility-extra-large
for t in 0 1 6 5 3; do still x_tab$t 8 -previewTab $t $N; done
for p in inbox tax warranties shops; do still x_$p 7 -previewScreen $p $N; done
size large
stamp "clear looks over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still s_warm 20 -previewTab 0 $N
for t in 0 1 6 5 3; do still s_tab$t 8 -previewTab $t $N; done
for p in inbox tax warranties; do still s_$p 7 -previewScreen $p $N; done
stamp "clear small over"
