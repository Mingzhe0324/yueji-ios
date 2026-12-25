# 1.99.0 as it ships: every unit test, then the star path and the widget once more.
look light
clock 13
N="-festivalThemes NO -previewStill YES -moon.greeted.v1 YES"
units
bash preview/publish.sh
still x_warm 14 -previewScreen working $N
still x_path 8 -screenshotSample NO -previewSeed YES -previewRun 12 -previewScreen path $N
still x_moon1 6 -previewScreen moonwidgets $N
still x_moon2 6 -previewScreen moonwidgets2 $N
still x_moonms 6 -previewScreen moonwidgets -appLanguage ms $N
look dark
clock 21
still x_dpath 8 -screenshotSample NO -previewSeed YES -previewRun 12 -previewScreen path $N
look light
bash preview/publish.sh
FROM=1 film x_fpath 9 5 -screenshotSample NO -previewSeed YES -previewRun 12 -previewScreen path -festivalThemes NO -moon.greeted.v1 YES
bash preview/publish.sh
