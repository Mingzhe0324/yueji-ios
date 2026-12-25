# The redesign, third look: the pages of the last round of edits, then Chinese and Malay, then the small iPhone.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still o1 16 -previewTab 0 $N
for p in category categories ai backups notify splits tax claims bills; do still a_$p 8 -previewScreen $p $N; done
still a_notify2 8 -previewScreen notify -previewScroll 640 $N
still a_claims2 8 -previewScreen claimlist $N
stamp "edits over"
bash preview/publish.sh
Z="-appLanguage zh"
for t in 0 1 6 5 3; do still z_tab$t 9 -previewTab $t $N $Z; done
for p in settings notify looks bills account friend claims tax category parked health backups; do still z_$p 8 -previewScreen $p -previewScope preview $N $Z; done
stamp "chinese over"
bash preview/publish.sh
M="-appLanguage ms"
for t in 0 1 6 5 3; do still y_tab$t 9 -previewTab $t $N $M; done
for p in settings notify looks bills account friend claims tax category parked health backups; do still y_$p 8 -previewScreen $p -previewScope preview $N $M; done
stamp "malay over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still s_warm 20 -previewTab 0 $N
for t in 0 1 6 5 3; do still s_tab$t 9 -previewTab $t $N; done
for p in settings bills account friend tax category parked parking savings scan year; do still s_$p 8 -previewScreen $p -previewScope preview $N; done
for t in 6 5 3; do still sy_tab$t 9 -previewTab $t $N $M; done
stamp "small over"
bash preview/publish.sh
