# The everyday sky in motion: the opening, the sky coming in, the first flourish of the day. Then the walk through every page.
look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+ -moon.greeted.v1 YES -openingAnimationEnabled YES"
still warm 20 -previewTab 0 -festivalThemes NO -yearStory.offered.v1 2026+
for s in kites planes butterflies seeds; do film h_$s 9 5 -previewTab 0 -skyScene $s -sky.greeted.v1 0 $N; done
stamp "films over"
bash preview/publish.sh
for s in balloons blossoms bubbles lanterns; do film h_$s 9 5 -previewTab 0 -skyScene $s -sky.greeted.v1 0 $N; done
look dark
clock 21
for s in butterflies balloons; do film hn_$s 9 5 -previewTab 0 -skyScene $s -sky.greeted.v1 0 $N; done
look light
clock off
stamp "more films over"
bash preview/publish.sh
walk
stamp "walk over"
bash preview/publish.sh
