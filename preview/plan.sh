# 2.0.0: the story's card below the budget: the page as it opens, the card with one month and with a whole year, the
# moon's offer in three languages, light and dark, and on a small phone.
look light
clock 13
N="-festivalThemes NO -moon.greeted.v1 YES -previewTab 0"
S="-previewStill YES"
F="-screenshotSample NO -previewSeed YES -previewRun 14"
D="-yearStory.offered.v1 2026+"
O="-yearStory.offered.v1 none"
still k_rest 14 $N $S $D
still k_card 9 $F $N $S $D -previewScroll 560
bash preview/publish.sh
still k_year 9 $N $S $D -previewYear 1 -previewScroll 560
still k_card_zh 9 $F $N $S $D -previewScroll 560 -appLanguage zh
still k_card_ms 9 $F $N $S $D -previewScroll 560 -appLanguage ms
still k_offer_zh 9 $F $N $S $O -appLanguage zh
still k_offer_ms 9 $F $N $S $O -appLanguage ms
still k_past 9 $N $S $D -previewYear 1
film k_enter 10 8 $F $N $O
bash preview/publish.sh
look dark
clock 21
still k_rest_dark 9 $F $N $S $D
still k_card_dark 9 $F $N $S $D -previewScroll 560
still k_offer_dark 9 $F $N $S $O
bash preview/publish.sh
size accessibility-extra-large
still k_offer_big 9 $F $N $S $O
still k_card_big 9 $F $N $S $D -previewScroll 900
size large
phone "iPhone SE (3rd generation)"
look light
still k_se_rest 16 $F $N $S $D
still k_se_offer 9 $F $N $S $O
still k_se_card 9 $F $N $S $D -previewScroll 560
bash preview/publish.sh
