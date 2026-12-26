# The star's new way, filmed; then the changed pages in the dark, in Chinese and Malay, in large text and on the small phone.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
G="-previewPages YES -previewScope preview $N"
still warm 20 -previewTab 0 $N
motion testSaveStar
motion testCardStar
stamp "stars again over"
bash preview/publish.sh
look dark
for s in ownership claimmatch openprices pricealerts tripmap category filter batch langpack stockimport networthitem vehiclenew correct photo receiptcompare claimreceipt items; do still d_$s 7 -previewScreen x_$s $G; done
still d_airesult_b 7 -previewScreen x_airesult -previewScroll 640 $G
still d_detail 7 -previewScreen detail $G
look light
for l in zh ms; do for s in ownership claimmatch networthitem vehiclenew correct category langpack stockimport; do still ${l}_$s 7 -previewScreen x_$s -appLanguage $l $G; done; done
size accessibility-extra-large
for s in networthitem vehiclenew correct fuelcalc category claimreceipt; do still big_$s 8 -previewScreen x_$s $G; done
size large
stamp "changed dark over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still s_warm 25 -previewTab 0 $N
for s in fuelcalc networthitem vehiclenew correct category items; do still s_$s 8 -previewScreen x_$s $G; done
stamp "changed small over"
bash preview/publish.sh
