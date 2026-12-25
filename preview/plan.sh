# 2.2.0: the savings jar on the Home Screen, at its real sizes; then the unit tests with its new ones.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still w_jar1 16 -previewScreen jarwidgets $N
still w_jar2 6 -previewScreen jarwidgets2 $N
still w_jar3 6 -previewScreen jarwidgets3 $N
still w_jar1_zh 6 -previewScreen jarwidgets -appLanguage zh $N
still w_jar3_ms 6 -previewScreen jarwidgets3 -appLanguage ms $N
look dark
still w_jar1_dark 6 -previewScreen jarwidgets $N
still w_jar2_dark 6 -previewScreen jarwidgets2 $N
look light
cp /tmp/motionapp.txt "$OUT/notes.txt" 2>/dev/null
stamp "walls over"
bash preview/publish.sh
units
