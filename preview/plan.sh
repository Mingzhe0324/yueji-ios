# 2.3.0's everyday sky: all eight on the Overview, by day and by night, and their flourish held in the middle.
look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
still warm 20 -previewTab 0 $N
for s in planes seeds bubbles butterflies blossoms balloons kites lanterns; do still l_$s 9 -previewTab 0 -skyScene $s $N; done
stamp "light over"
bash preview/publish.sh
for s in planes seeds bubbles butterflies blossoms balloons kites lanterns; do still f_$s 8 -previewTab 0 -skyScene $s -previewShow 1.15 $N; done
still page_sky 9 -previewScreen sky $N
still page_settings 9 -previewScreen settings -previewScroll 500 $N
stamp "flourish over"
bash preview/publish.sh
look dark
clock 21
for s in planes seeds bubbles butterflies blossoms balloons kites lanterns; do still n_$s 9 -previewTab 0 -skyScene $s $N; done
for s in planes seeds bubbles butterflies blossoms balloons kites lanterns; do still g_$s 8 -previewTab 0 -skyScene $s -previewShow 1.15 $N; done
still page_sky_dark 9 -previewScreen sky $N
stamp "dark over"
bash preview/publish.sh
look light
clock 13
still t_ledger 9 -previewTab 1 -skyScene balloons $N
still t_tools 9 -previewTab 6 -skyScene kites $N
still t_accounts 9 -previewTab 5 -skyScene blossoms $N
still t_friends 9 -previewTab 3 -skyScene bubbles $N
still t_scrolled 9 -previewTab 0 -skyScene butterflies -previewScroll 500 $N
stamp "tabs over"
bash preview/publish.sh
