# 2.3.0: a story for each month. Every scene of this month and of a whole one, then the year's, the button, and the tests.
look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+"
still warm 16 -previewTab 0 $N
for s in opening total busiest category place biggest calm stars closing; do still d_$s 9 -previewScreen scene -previewStoryMonth 2026-12 -previewScene $s -previewAt 4 $N; done
stamp "december over"
bash preview/publish.sh
for s in opening total busiest category place biggest calm stars closing; do still n_$s 9 -previewScreen scene -previewStoryMonth 2026-11 -previewScene $s -previewAt 4 $N; done
still d_festive 9 -previewScreen scene -previewStoryMonth 2026-12 -previewScene opening -previewAt 4 -yearStory.offered.v1 2026+
for s in opening busiest stars closing; do still y_$s 9 -previewScreen scene -previewScene $s -previewAt 4 $N; done
still review 9 -previewScreen review $N
still year 9 -previewScreen year $N
still path 12 -previewScreen path -previewScroll 9000 $N
stamp "scenes over"
bash preview/publish.sh
units
stamp "units over"
bash preview/publish.sh
Z="-appLanguage zh"; M="-appLanguage ms"
for s in opening total busiest category place biggest calm stars closing; do still z_$s 9 -previewScreen scene -previewStoryMonth 2026-12 -previewScene $s -previewAt 4 $N $Z; still m_$s 9 -previewScreen scene -previewStoryMonth 2026-12 -previewScene $s -previewAt 4 $N $M; done
stamp "words over"
bash preview/publish.sh
size accessibility-extra-large
for s in opening total busiest category place biggest calm stars closing; do still x_$s 9 -previewScreen scene -previewStoryMonth 2026-12 -previewScene $s -previewAt 4 $N; done
stamp "large over"
bash preview/publish.sh
