# The sky beside the words: the other tabs, scrolled pages, its own page, other languages, large lettering, a small phone.
look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
F="-yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
still warm 20 -previewTab 0 $N
for s in planes balloons kites; do for t in ledger:1 tools:6 accounts:5 friends:3; do still t_${t%%:*}_$s 8 -previewTab ${t##*:} -skyScene $s $N; done; done
for t in ledger:1 accounts:5; do still t_${t%%:*}_newYear 8 -previewTab ${t##*:} -festivalPreview newYear $F; done
stamp "tabs over"
bash preview/publish.sh
for p in 24 60 110; do still scroll_$p 9 -previewTab 0 -skyScene balloons -previewScroll $p $N; done
still c_blossoms 9 -previewScreen sky -skyScene blossoms $N
still c_butterflies 9 -previewScreen sky -skyScene butterflies $N
still c_newYear 9 -previewScreen sky -festivalPreview newYear $F
still c_christmas 9 -previewScreen sky -festivalPreview christmas $F
still z_kites 9 -previewTab 0 -skyScene kites -appLanguage zh $N
still m_kites 9 -previewTab 0 -skyScene kites -appLanguage ms $N
still m_hariRaya 9 -previewTab 0 -festivalPreview hariRaya -appLanguage ms $F
size extra-extra-large
still xl_balloons 12 -previewTab 0 -skyScene balloons $N
size accessibility-extra-large
still xx_balloons 12 -previewTab 0 -skyScene balloons $N
still xx_tools 9 -previewTab 6 -skyScene balloons $N
size large
stamp "pages over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still e_warm 24 -previewTab 0 $N
still e_balloons 12 -previewTab 0 -skyScene balloons $N
still e_newYear 9 -previewTab 0 -festivalPreview newYear $F
still e_accounts 14 -previewTab 5 -skyScene balloons $N
still e_tools 9 -previewTab 6 -skyScene planes $N
stamp "small over"
bash preview/publish.sh
