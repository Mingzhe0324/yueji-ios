# 1.99.0: the widget after its corrections, the waits, and what the living moon costs while nothing happens.
look light
clock 13
N="-festivalThemes NO -previewStill YES -moon.greeted.v1 YES"
still w_warm 14 -previewScreen working $N
still w_working 4 -previewScreen working $N
still w_reading 4 -previewScreen reading $N
still w_moon1 6 -previewScreen moonwidgets $N
still w_moon2 6 -previewScreen moonwidgets2 $N
still w_moonzh 6 -previewScreen moonwidgets -appLanguage zh $N
still w_moonms 6 -previewScreen moonwidgets -appLanguage ms $N
still w_thirty 7 -previewScreen milestone -previewDays 30 $N
bash preview/publish.sh
size accessibility-large
still w_lmoon 6 -previewScreen moonwidgets $N
still w_lworking 4 -previewScreen working $N
size large
look dark
still w_dmoon 6 -previewScreen moonwidgets $N
still w_dworking 4 -previewScreen working $N
look light
bash preview/publish.sh
FROM=7 film f_greet 17 5 -screenshotSample NO -previewSeed YES -previewRun 12 -festivalThemes NO -moon.greeted.v1 NO
still d_guide3 6 -previewScreen guidetopic -previewTopic stars -previewStep 2 $N
still d_guidew 6 -previewScreen guidetopic -previewTopic widget -previewStep 0 $N
still w_path 8 -screenshotSample NO -previewSeed YES -previewRun 12 -previewScreen path $N
bash preview/publish.sh
profile testIdle 12
profile testIdleStill 12
bash preview/publish.sh
