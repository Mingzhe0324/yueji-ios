# 2.1.0: the pages with nothing in them, in the app's own layout, and the shower of a big deposit.
look light
clock 13
N="-festivalThemes NO -previewStill YES -screenshotSample NO -previewSeed YES"
still r_none 14 -previewScreen savings $N
still r_none_ms 9 -previewScreen savings -appLanguage ms $N
still r_none_zh 9 -previewScreen savings -appLanguage zh $N
still r_wall 9 -previewScreen empty $N
still r_debts 9 -previewScreen debts $N
still r_twice 9 -previewScreen duplicates $N
still r_warranty 9 -previewScreen warranties $N
still r_travel 9 -previewScreen travel $N
still r_shopping 9 -previewScreen shopping $N
bash preview/publish.sh
motion testJar
bash preview/publish.sh
look dark
still r_none_dark 9 -previewScreen savings $N
still r_debts_dark 9 -previewScreen debts $N
look light
size accessibility-extra-large
still r_none_big 9 -previewScreen savings $N
still r_travel_big 9 -previewScreen travel -appLanguage ms $N
still r_warranty_big 9 -previewScreen warranties $N
size large
phone "iPhone SE (3rd generation)"
still r_none_se 16 -previewScreen savings $N
still r_travel_se 9 -previewScreen travel $N
stamp "empty over"
bash preview/publish.sh
