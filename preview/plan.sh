# Trials, pictures only: the tab bar choosing its own look over dark cards; a still, soft sky behind the inner pages.
look light
clock 13
N="-festivalThemes NO -moon.greeted.v1 YES -yearStory.offered.v1 2026+ -previewStill YES"
still s_first 14 $N -previewTab 0
for at in 290 350; do
  still s_bar_now_$at 9 $N -previewTab 0 -previewScroll $at
  still s_bar_free_$at 9 $N -previewTab 0 -previewScroll $at -previewBarsFree YES
done
still s_acc_now 9 $N -previewTab 5 -previewScroll 150
still s_acc_free 9 $N -previewTab 5 -previewScroll 150 -previewBarsFree YES
bash preview/publish.sh
for page in detail friend health year editor account; do
  still s_${page}_0 7 $N -previewScreen $page
  still s_${page}_7 7 $N -previewScreen $page -previewSky 0.7
done
bash preview/publish.sh
look dark
clock 21
for page in detail friend health editor; do
  still s_dark_${page}_0 7 $N -previewScreen $page
  still s_dark_${page}_7 7 $N -previewScreen $page -previewSky 0.7
done
bash preview/publish.sh
