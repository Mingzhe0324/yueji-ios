# 1.89.0: splitting in the main form, the options below it; then units and the walkthrough.
look light
clock 13
N="-festivalThemes NO"
still warm 7 -previewScreen review $N
still a_editor_low 8 -previewScreen editor -previewScroll 400 $N
for y in 400 650 1000 1600; do still a_split_$y 8 -previewScreen split -previewScroll $y $N; done
still a_addaccount 6 -previewScreen addaccount $N
look dark
still b_split 8 -previewScreen split -previewScroll 650 $N
look light
size accessibility-extra-large
for y in 1200 1900; do still c_split_$y 8 -previewScreen split -previewScroll $y $N; done
still c_shopping 6 -previewScreen shopping $N
size large
bash preview/publish.sh
units
bash preview/publish.sh
walk
