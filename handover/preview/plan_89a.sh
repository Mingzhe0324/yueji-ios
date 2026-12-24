# 1.89.0: adding an account, splitting, the shopping list; then units. Needs the lines of drafts/next_driver.txt in driver.swift.
look light
clock 13
N="-festivalThemes NO"
still warm 7 -previewScreen review $N
for s in addaccount editaccount split shopping; do still a_$s 6 -previewScreen $s $N; done
still a_split_low 8 -previewScreen split -previewScroll 700 $N
still a_split_low2 8 -previewScreen split -previewScroll 1100 $N
still a_addaccount_zh 6 -previewScreen addaccount $N -appLanguage zh-Hans
look dark
for s in addaccount split; do still b_$s 6 -previewScreen $s $N; done
still b_split_low 8 -previewScreen split -previewScroll 700 $N
look light
size accessibility-extra-large
for s in addaccount shopping; do still c_$s 6 -previewScreen $s $N; done
still c_split_low 8 -previewScreen split -previewScroll 1500 $N
size large
bash preview/publish.sh
units
