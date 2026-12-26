# The pages changed last, the greeting line in three languages and large text, the star's flight, the small phone.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
G="-previewPages YES -previewScope preview $N"
still warm 20 -previewTab 0 $N
for s in fuelcalc batch txshot langpack; do still z_$s 7 -previewScreen x_$s $G; done
still z_fuelcalc_b 8 -previewScreen x_fuelcalc -previewScroll 640 $G
for s in allocate stockscan statement; do still z_$s 7 -previewScreen $s $G; done
for l in zh ms en; do still z_over_$l 9 -previewTab 0 -appLanguage $l $N; still z_scrl_$l 9 -previewTab 0 -previewScroll 150 -appLanguage $l $N; done
for l in zh ms; do still z_fuelcalc_$l 8 -previewScreen x_fuelcalc -appLanguage $l $G; done
size extra-extra-large
still z_over_xxl 9 -previewTab 0 $N
size accessibility-extra-large
still z_over_big 9 -previewTab 0 $N
still z_fuelcalc_big 8 -previewScreen x_fuelcalc $G
size large
stamp "greeting over"
bash preview/publish.sh
motion testSaveStar
motion testCardStar
stamp "stars over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still s_warm 25 -previewTab 0 $N
for t in 0 1 6 5 3; do still s_tab$t 9 -previewTab $t $N; done
for l in zh ms; do still s_over_$l 9 -previewTab 0 -appLanguage $l $N; done
still s_scrl 9 -previewTab 0 -previewScroll 150 $N
for s in fuelcalc; do still s_$s 8 -previewScreen x_$s $G; done
stamp "small phone over"
bash preview/publish.sh
