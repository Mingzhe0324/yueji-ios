# The everyday sky: the unit tests, then films of the opening, the sky coming in and its first flourish of the day.
look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+ -moon.greeted.v1 YES -openingAnimationEnabled YES"
still warm 20 -previewTab 0 -festivalThemes NO
units
stamp "units over"
bash preview/publish.sh
still again 16 -previewTab 0 -festivalThemes NO
for s in kites balloons blossoms planes; do film h_$s 9 5 -previewTab 0 -skyScene $s -sky.greeted.v1 0 $N; done
stamp "films over"
bash preview/publish.sh
for s in seeds bubbles butterflies lanterns; do film h_$s 9 5 -previewTab 0 -skyScene $s -sky.greeted.v1 0 $N; done
stamp "more films over"
bash preview/publish.sh
