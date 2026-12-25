# 2.1.0: the moon beside a transfer's amount, with the quick amounts below it; then the unit tests once more.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still t_en 16 -previewScreen transfer $N
still t_kind 8 -previewScreen transferentry $N
still t_ms 8 -previewScreen transfer -appLanguage ms $N
phone "iPhone SE (3rd generation)"
still t_se 16 -previewScreen transfer $N
stamp "transfer looked"
bash preview/publish.sh
phone "iPhone 17 Pro"
look dark
still t_dark 16 -previewScreen transfer -appLanguage zh $N
size extra-extra-large
still t_big 9 -previewScreen transfer $N
size accessibility-extra-large
still t_huge 9 -previewScreen transfer $N
size large
look light
stamp "transfer all"
bash preview/publish.sh
units
