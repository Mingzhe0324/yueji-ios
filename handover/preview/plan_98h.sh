# 1.98.0: when each sound and touch plays, then the new part of Settings in three languages.
look light
clock 13
motion testHear
bash preview/publish.sh
N="-festivalThemes NO"
still h_en 5 -previewScreen looks -previewScroll 900 $N
still h_zh 5 -previewScreen looks -previewScroll 900 -appLanguage zh $N
still h_ms 5 -previewScreen looks -previewScroll 900 -appLanguage ms $N
still h_about 5 -previewScreen about $N
look dark
clock 21
still h_night 5 -previewScreen looks -previewScroll 900 $N
bash preview/publish.sh
