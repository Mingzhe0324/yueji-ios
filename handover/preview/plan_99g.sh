# 1.99.0: the sheet of long runs as a piece of night sky, then the stars from tap to tap and the walk through the app.
look light
clock 13
N="-festivalThemes NO -previewStill YES -moon.greeted.v1 YES -screenshotSample NO -previewSeed YES"
still y_warm 14 -previewScreen moments -previewRun 21 $N
still y_moments 6 -previewScreen moments -previewRun 21 $N
still y_moments3 6 -previewScreen moments -previewRun 3 $N
still y_moments140 6 -previewScreen moments -previewRun 140 $N
still y_working 5 -previewScreen working $N
still y_momentsms 6 -previewScreen moments -previewRun 21 -appLanguage ms $N
size accessibility-large
still y_lmoments 6 -previewScreen moments -previewRun 21 $N
size large
look dark
still y_dworking 5 -previewScreen working $N
still y_dmoments 6 -previewScreen moments -previewRun 21 $N
look light
bash preview/publish.sh
motion testStars
bash preview/publish.sh
walk
bash preview/publish.sh
