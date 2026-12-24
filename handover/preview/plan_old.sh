# 1.83.0 as it was before the redesign: only for the before-and-after page.
N="-festivalThemes NO"
look light
clock 13
still z_warm 7 -previewTab 0 $N
for s in trips trip tripnew goalnew compare savings bills year; do still z_$s 6 -previewScreen $s $N; done
bash preview/publish.sh
