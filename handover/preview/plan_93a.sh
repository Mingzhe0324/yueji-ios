# 1.93.0: goals and bills answered in the list, headlines closer to their cards.
N="-festivalThemes NO"
look light
clock 13
still k_warm 7 -previewTab 0 $N
for s in savings bills review tax networth car health; do still k_$s 6 -previewScreen $s $N; done
bash preview/publish.sh
motion testPlans
bash preview/publish.sh
look dark
for s in savings bills; do still k_dark_$s 6 -previewScreen $s $N; done
look light
size accessibility-extra-large
for s in savings bills; do still k_big_$s 6 -previewScreen $s $N; done
size large
for l in ms zh-Hans; do for s in savings bills; do still k_${l}_$s 6 -previewScreen $s $N -appLanguage $l; done; done
bash preview/publish.sh
units
bash preview/publish.sh
