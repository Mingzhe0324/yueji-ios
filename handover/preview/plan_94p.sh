# 1.94.0, final files: one picture of every page the before-and-after page shows, the unit tests, a whole trip.
N="-festivalThemes NO"
look light
clock 13
still w_warm 7 -previewTab 0 $N
still w_overview 6 -previewTab 0 $N
still w_ledger 6 -previewTab 1 $N
still w_accounts 6 -previewTab 5 $N
still w_friends 6 -previewTab 3 $N
for s in editor income account friend chong car review challenges compare goalnew kinds savings settle about; do still w_$s 6 -previewScreen $s $N; done
for s in trips trip tripempty tripentry widgets; do still w_$s 6 -previewScreen $s $N; done
size accessibility-extra-large
for s in trips savings; do still w_big_$s 6 -previewScreen $s $N; done
size large
bash preview/publish.sh
units
bash preview/publish.sh
motion testTrip
bash preview/publish.sh
