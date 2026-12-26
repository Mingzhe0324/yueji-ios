# The sky beside the words: the Overview by day and by night, ordinary days, New Year and festivals with pictures.
look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
F="-yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
still warm 20 -previewTab 0 $N
for s in planes seeds bubbles butterflies; do still l_$s 9 -previewTab 0 -skyScene $s $N; done
stamp "first over"
bash preview/publish.sh
for s in blossoms balloons kites lanterns; do still l_$s 9 -previewTab 0 -skyScene $s $N; done
for f in newYear christmas chineseNewYear midAutumn; do still f_$f 9 -previewTab 0 -festivalPreview $f $F; done
stamp "day over"
bash preview/publish.sh
for s in planes seeds bubbles butterflies blossoms balloons kites lanterns; do still s_$s 8 -previewTab 0 -skyScene $s -previewShow 1.15 $N; done
still s_newYear 8 -previewTab 0 -previewShow 1.15 -festivalPreview newYear $F
still s_christmas 8 -previewTab 0 -previewShow 1.15 -festivalPreview christmas $F
stamp "flourish over"
bash preview/publish.sh
look dark
clock 21
for s in planes seeds bubbles butterflies blossoms balloons kites lanterns; do still d_$s 9 -previewTab 0 -skyScene $s $N; done
for f in newYear chineseNewYear hariRaya deepavali; do still df_$f 9 -previewTab 0 -festivalPreview $f $F; done
still ds_newYear 8 -previewTab 0 -previewShow 1.15 -festivalPreview newYear $F
still ds_butterflies 8 -previewTab 0 -previewShow 1.15 -skyScene butterflies $N
stamp "night over"
bash preview/publish.sh
