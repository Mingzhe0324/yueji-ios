# 1.99.0: the moon speaks first, the guide's star pages, small text and large, then the stars from tap to tap.
look light
clock 13
N="-festivalThemes NO -previewStill YES -moon.greeted.v1 YES"
still d_guide1 6 -previewScreen guidetopic -previewTopic stars -previewStep 0 $N
still d_guide2 6 -previewScreen guidetopic -previewTopic stars -previewStep 1 $N
still d_guide3 6 -previewScreen guidetopic -previewTopic stars -previewStep 2 $N
still d_guidew 6 -previewScreen guidetopic -previewTopic widget -previewStep 0 $N
still d_guideo 6 -previewScreen guidetopic -previewTopic expense -previewStep 0 $N
still d_guidezh 6 -previewScreen guidetopic -previewTopic stars -previewStep 2 -appLanguage zh $N
bash preview/publish.sh
film f_greet 9 6 -screenshotSample NO -previewSeed YES -previewRun 12 -openingAnimationEnabled YES -festivalThemes NO
bash preview/publish.sh
motion testStars
bash preview/publish.sh
