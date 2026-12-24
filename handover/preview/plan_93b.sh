# 1.93.0, first build: the sheet of kinds, the bar above the number pad, goals and bills in the list.
N="-festivalThemes NO"
look light
clock 13
still k_warm 7 -previewTab 0 $N
still k_kinds 6 -previewScreen kinds $N
bash preview/publish.sh
for s in savings bills income transferentry receivedincome settle; do still k_$s 6 -previewScreen $s $N; done
bash preview/publish.sh
motion testKinds
bash preview/publish.sh
motion testQuickIncome
motion testPlans
bash preview/publish.sh
look dark
for s in kinds savings bills; do still k_dark_$s 6 -previewScreen $s $N; done
look light
size accessibility-extra-large
for s in kinds savings bills; do still k_big_$s 6 -previewScreen $s $N; done
size large
for l in ms zh-Hans; do for s in kinds savings bills; do still k_${l}_$s 6 -previewScreen $s $N -appLanguage $l; done; done
bash preview/publish.sh
