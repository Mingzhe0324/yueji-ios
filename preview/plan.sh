# The dark year card on its way under the tab bar, light and dark, and on the small iPhone.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still h_warm 16 -previewTab 0 $N
for y in 290 310 330 350 370 390 420; do still h_tab0_$y 7 -previewTab 0 -previewScroll $y $N; done
stamp "card light over"
bash preview/publish.sh
look dark
clock 21
still hd_tab0_350 7 -previewTab 0 -previewScroll 350 $N
still hd_tab5 7 -previewTab 5 $N
still hd_detail 7 -previewScreen detail $N
look light
clock 13
phone "iPhone SE (3rd generation)"
still hs_warm 20 -previewTab 0 $N
for y in 400 450 500 550; do still hs_tab0_$y 7 -previewTab 0 -previewScroll $y $N; done
still hs_tab5 7 -previewTab 5 $N
for p in detail settings; do still hs_$p 7 -previewScreen $p $N; done
stamp "card over"
