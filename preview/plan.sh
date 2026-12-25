# The redesign, second look: the pages changed since the first compile, then the dark look, the small iPhone and large text.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still o1 16 -previewTab 0 $N
for p in parking parked parkdetail; do still a_$p 9 -previewScreen $p -previewScope preview $N; done
for p in parking parked parkdetail; do still b_$p 9 -previewScreen $p -previewScope preview -previewScroll 640 $N; done
stamp "parking over"
bash preview/publish.sh
for p in billpage claimpage incomepage taxsum pricescan priceitem budgetsaved export months scan about claims tax goal fuel debts challenges bills; do still c_$p 8 -previewScreen $p $N; done
still c_scanned 9 -previewScreen scanned $N
still t1 9 -previewTab 6 $N
stamp "pages over"
bash preview/publish.sh
for p in 0 1 2 3 4; do still g_$p 9 -previewScreen guidewall -previewStep $p $N; done
for p in scanned about pricescan billpage claimpage incomepage taxsum priceitem tax; do still d_$p 8 -previewScreen $p -previewScroll 640 $N; done
stamp "light over"
bash preview/publish.sh
look dark
clock 21
for t in 0 1 6 5 3; do still n_tab$t 9 -previewTab $t $N; done
for p in parked parking scan billpage claimpage tax settings bills account friend savings review networth taxsum; do still n_$p 8 -previewScreen $p -previewScope preview $N; done
still n_o2 9 -previewTab 0 -previewScroll 560 $N
stamp "dark over"
bash preview/publish.sh
look light
clock 13
size accessibility-extra-large
for t in 0 1 6 5 3; do still x_tab$t 9 -previewTab $t $N; done
for p in parked parking scan billpage claimpage settings bills account friend; do still x_$p 8 -previewScreen $p -previewScope preview $N; done
stamp "large over"
bash preview/publish.sh
