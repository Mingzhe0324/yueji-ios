# 3.2.0: a transfer that changes the order of the cards, then dark, large text and the small iPhone.
motion testCardStar
stamp "star over"
bash preview/publish.sh
look dark
clock 21
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still n_warm 16 -previewTab 0 $N
for t in 0 1 6 5 3; do still n_tab$t 9 -previewTab $t $N; done
for p in account friend savings review settings editor detail; do still n_$p 8 -previewScreen $p $N; done
stamp "dark over"
bash preview/publish.sh
look light
clock 13
size accessibility-extra-large
for t in 0 1 6 5 3; do still x_tab$t 9 -previewTab $t $N; done
for p in account review savings; do still x_$p 8 -previewScreen $p $N; done
size large
stamp "large over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still s_warm 20 -previewTab 0 $N
for t in 0 1 6 5 3; do still s_tab$t 9 -previewTab $t $N; done
stamp "small over"
bash preview/publish.sh
