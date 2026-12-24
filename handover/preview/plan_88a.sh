# 1.88.0: the Challenges page after its crash, at every size, then units and the walkthrough.
look light
clock 13
N="-festivalThemes NO"
still warm 6 -previewScreen review $N
still a_challenges 6 -previewScreen challenges $N
still a_challenges_low 7 -previewScreen challenges -previewScroll 500 $N
still a_challenges_new 6 -previewScreen challenges $N -screenshotSample NO
still a_challenges_ms 6 -previewScreen challenges $N -appLanguage ms
look dark
still d_challenges 6 -previewScreen challenges $N
still d_forecast 6 -previewScreen forecast $N -screenshotSample NO
look light
size accessibility-extra-large
still e_challenges 6 -previewScreen challenges $N
still e_challenges_low 7 -previewScreen challenges -previewScroll 900 $N
size large
bash preview/publish.sh
units
bash preview/publish.sh
walk
