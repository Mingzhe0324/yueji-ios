# 2.0.0: the story's card on the Overview with one month of entries, a whole year, by day and by night, three languages.
look light
clock 13
N="-festivalThemes NO -moon.greeted.v1 YES -previewStill YES -previewTab 0"
F="-previewSeed YES -previewRun 14 -yearStory.offered.v1 2026"
still k_first 14 $N
still k_card 9 $F $N -previewScroll 420
still k_card_zh 9 $F $N -previewScroll 420 -appLanguage zh
still k_card_ms 9 $F $N -previewScroll 420 -appLanguage ms
still k_year 9 $N -previewYear 1 -previewScroll 420
bash preview/publish.sh
look dark
clock 21
still k_card_dark 9 $F $N -previewScroll 420
size accessibility-extra-large
still k_card_big 9 $F $N -previewScroll 700
bash preview/publish.sh
