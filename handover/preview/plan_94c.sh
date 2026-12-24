# 1.94.0, third build: first why the icon's shortcut stays shut when the app is closed, then what changed since the first two builds.
N="-festivalThemes NO"
look light
clock 13
still r_warm 7 -previewTab 0 $N
motion testIconCold
bash preview/publish.sh
for s in trips trip tripempty tripentry trippick widgets; do still r_$s 6 -previewScreen $s $N; done
still r_trip3 6 -previewScreen trip -previewScroll 1500 $N
size accessibility-extra-large
for s in trips trip tripempty tripentry savings; do still r_big_$s 6 -previewScreen $s $N; done
size large
still r_zh_forecast 6 -previewScreen forecast $N -appLanguage zh-Hans
for l in ms zh-Hans; do for s in trip tripempty tripentry; do still r_${l}_$s 6 -previewScreen $s $N -appLanguage $l; done; done
look dark
for s in tripempty tripentry; do still r_dark_$s 6 -previewScreen $s $N; done
look light
bash preview/publish.sh
motion testTrip
bash preview/publish.sh
units
bash preview/publish.sh
