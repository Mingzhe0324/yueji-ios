look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+"
P="-previewScope preview"
still warm 16 -previewTab 0 $N -previewCloud in
look dark
for s in in failed conflict out; do still dark_cloud_$s 9 -previewScreen cloud -previewCloud $s $N; done
for s in review billpage recent statement credits stockpage export; do still dark_$s 9 -previewScreen $s -previewPages YES $P $N; done
stamp "dark over"
bash preview/publish.sh
size accessibility-extra-large
look light
for s in in conflict out; do still x_cloud_$s 9 -previewScreen cloud -previewCloud $s $N; done
for s in review billpage recent statement credits stockpage export compare; do still x_$s 9 -previewScreen $s -previewPages YES $P $N; done
stamp "large over"
bash preview/publish.sh
