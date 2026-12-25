# 2.0.0: the moon's offer in three languages, light, dark, large text and on a small phone; the card writing in view;
# light over the gold buttons; the biggest month's tower turning gold; the planets on their way.
look light
clock 13
N="-festivalThemes NO -moon.greeted.v1 YES"
F="-previewSeed YES -previewRun 14"
S="-previewScreen scene -festivalThemes NO"
still w_first 14 -previewTab 0 $N -previewStill YES
film w_offer 11 6 $F $N
bash preview/publish.sh
still w_offer_zh 9 $F $N -previewStill YES -appLanguage zh
still w_offer_ms 9 $F $N -previewStill YES -appLanguage ms
for t in 0.30 0.45 0.60 0.80; do still w_gold_$t 5 $S -previewScene month -previewAt $t -previewFrom total; done
still w_cat 5 $S -previewScene category -previewAt 5
still w_cat2 5 $S -previewScene category -previewAt 2.75
bash preview/publish.sh
look dark
clock 21
still w_offer_dark 9 $F $N -previewStill YES
size accessibility-extra-large
still w_offer_big 9 $F $N -previewStill YES
size large
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
look light
still w_offer_se 16 $F $N -previewStill YES
bash preview/publish.sh
