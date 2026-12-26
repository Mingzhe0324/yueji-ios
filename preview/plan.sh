# New Year's fireworks, and the everyday sky once more: behind the page, and the flourish held in the middle.
look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
Y="-festivalPreview newYear -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
still warm 20 -previewTab 0 $N
still ny_home 9 -previewTab 0 $Y
still ny_show 8 -previewTab 0 -previewShow 1.15 $Y
still ny_show2 8 -previewTab 0 -previewShow 1.7 $Y
still ny_page 9 -previewScreen sky $Y
still ny_ledger 9 -previewTab 1 $Y
for s in planes seeds butterflies kites; do still l_$s 9 -previewTab 0 -skyScene $s $N; done
stamp "new year over"
bash preview/publish.sh
for s in planes seeds bubbles butterflies blossoms balloons kites lanterns; do still f_$s 8 -previewTab 0 -skyScene $s -previewShow 1.15 $N; done
stamp "flourish over"
bash preview/publish.sh
look dark
clock 21
still ny_home_d 14 -previewTab 0 $Y
still ny_show_d 8 -previewTab 0 -previewShow 1.15 $Y
for s in planes seeds bubbles butterflies blossoms balloons kites lanterns; do still g_$s 8 -previewTab 0 -skyScene $s -previewShow 1.15 $N; done
for s in ledger:1 tools:6 accounts:5 friends:3; do still td_${s%%:*} 9 -previewTab ${s##*:} -skyScene lanterns $N; done
stamp "night over"
bash preview/publish.sh
look light
clock 13
Z="-appLanguage zh -moon.greeted.v1 YES"
M="-appLanguage ms -moon.greeted.v1 YES"
S="-festivalThemes NO -yearStory.offered.v1 2026+"
for s in opening busiest place calm closing; do still z_$s 9 -previewScreen scene -previewStoryMonth 2026-12 -previewScene $s -previewAt 4 $S $Z; still m_$s 9 -previewScreen scene -previewStoryMonth 2026-12 -previewScene $s -previewAt 4 $S $M; done
still y_closing 9 -previewScreen scene -previewScene closing -previewAt 2.2 $S
stamp "stories over"
bash preview/publish.sh
size accessibility-extra-large
still x_warm 14 -previewTab 0 $N
for s in opening total category closing; do still x_$s 9 -previewScreen scene -previewStoryMonth 2026-12 -previewScene $s -previewAt 4 $S; done
still x_ny 9 -previewTab 0 $Y
still x_sky 9 -previewScreen sky $N
stamp "large over"
bash preview/publish.sh
