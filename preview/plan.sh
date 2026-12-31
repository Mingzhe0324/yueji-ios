# 3.3.0: the celebration in its window, the star around the balances, solid notices, cards of one height.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still o1 16 -previewTab 0 $N
still a1 9 -previewTab 5 $N
still o2 9 -previewTab 0 -previewScroll 560 $N
still p_review 8 -previewScreen review $N
still p_year 8 -previewScreen year $N
bash preview/publish.sh
motion testCardStar
stamp "star over"
bash preview/publish.sh
look dark
clock 21
for t in 0 5; do still n_tab$t 9 -previewTab $t $N; done
look light
clock 13
still y_tab5 9 -previewTab 5 $N -appLanguage ms
still z_tab0 9 -previewTab 0 $N -appLanguage zh
still z_review 8 -previewScreen review $N -appLanguage zh
stamp "looks over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still s_warm 20 -previewTab 0 $N
for t in 0 5; do still s_tab$t 9 -previewTab $t $N; done
stamp "small over"
bash preview/publish.sh
