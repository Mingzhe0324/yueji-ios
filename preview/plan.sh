look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+"
P="-previewScope preview"
still warm 16 -previewTab 0 $N -previewCloud in
for l in zh ms; do
  for s in in failed conflict out; do still ${l}_cloud_$s 9 -previewScreen cloud -previewCloud $s -appLanguage $l $N; done
  for s in review billpage recent statement credits stockpage export compare; do still ${l}_$s 9 -previewScreen $s -previewPages YES -appLanguage $l $P $N; done
done
stamp "languages over"
bash preview/publish.sh
