# The pages that were blank when empty, once more; then the tests of the sky, the festivals and the planning tools.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES -openingAnimationEnabled NO"
B="-previewScope preview -previewBare YES $N"
F="-previewScope preview -previewBare first $N"
still warm 20 -previewTab 0 $N
for s in credits recent statement settle refunds x_earlier x_friendsum autostatus path x_planpick x_tripmap networth tax challenges debts settings; do still b_$s 6 -previewScreen $s $B; done
still b_tab0 6 -previewTab 0 $B
still b_path_first 6 -previewScreen path $F
still b_health_first 6 -previewScreen health $F
still b_import 7 -previewScreen x_stockimport $N
still b_import_b 7 -previewScreen x_stockimport -previewScroll 400 $N
stamp "blank pages over"
bash preview/publish.sh
units SkyTests MoneyPlanningTests DailyStarsTests
stamp "their tests over"
bash preview/publish.sh
units
stamp "every test over"
bash preview/publish.sh
