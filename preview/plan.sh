# 1.99.0: does the widget build, what it looks like at its hours, and what changed since the last pictures.
look light
clock 13
N="-festivalThemes NO -previewStill YES -moon.greeted.v1 YES"
still g_moon1 6 -previewScreen moonwidgets $N
still g_moon2 6 -previewScreen moonwidgets2 $N
bash preview/publish.sh
still g_moonzh 6 -previewScreen moonwidgets -appLanguage zh $N
still g_moonms 6 -previewScreen moonwidgets -appLanguage ms $N
still g_budget 6 -previewScreen widgets $N
still g_question 9 -screenshotSample NO -previewSeed YES -previewRun 12 $N
still g_bubble 9 -screenshotSample NO -previewSeed YES -previewRun 12 -previewAction bubble $N
still g_path 8 -screenshotSample NO -previewSeed YES -previewRun 12 -previewScreen path $N
still g_empty 5 -previewScreen empty $N
still g_thirty 7 -previewScreen milestone -previewDays 30 $N
bash preview/publish.sh
size accessibility-large
still g_lpath 8 -previewScreen path $N
still g_lgoal 5 -previewScreen goal $N
still g_lwidgets 6 -previewScreen moonwidgets $N
size large
look dark
clock 21
still h_moon1 6 -previewScreen moonwidgets $N
still h_question 9 -screenshotSample NO -previewSeed YES -previewRun 12 $N
still h_path 8 -previewScreen path $N
bash preview/publish.sh
look light
clock 13
motion testWidget
bash preview/publish.sh
