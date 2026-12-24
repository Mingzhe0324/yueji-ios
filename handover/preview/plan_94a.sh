# 1.94.0, first build: the trip pages, the savings goal form, the month comparison.
N="-festivalThemes NO"
look light
clock 13
still p_warm 7 -previewTab 0 $N
for s in trips trip tripnew tripedit trippick goalnew compare about; do still p_$s 6 -previewScreen $s $N; done
still p_trip2 6 -previewScreen trip -previewScroll 620 $N
still p_trip3 6 -previewScreen trip -previewScroll 1500 $N
still p_tripahead 6 -previewScreen tripahead $N
bash preview/publish.sh
still p_overview 6 -previewTab 0 -previewTrips YES -previewScroll 500 $N
look dark
for s in trips trip tripnew goalnew compare; do still p_dark_$s 6 -previewScreen $s $N; done
look light
size accessibility-extra-large
for s in trips trip tripnew trippick goalnew compare savings bills; do still p_big_$s 6 -previewScreen $s $N; done
size large
bash preview/publish.sh
for l in ms zh-Hans; do for s in trips trip tripnew goalnew compare forecast; do still p_${l}_$s 6 -previewScreen $s $N -appLanguage $l; done; done
bash preview/publish.sh
units
bash preview/publish.sh
