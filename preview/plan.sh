# The foot of the pages: the tab bar over dark cards, the buttons of a page, a page without a bar.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still g_warm 16 -previewTab 0 $N
for y in 250 300 350 400 450 500; do still g_tab0_$y 7 -previewTab 0 -previewScroll $y $N; done
for y in 0 60 120 180; do still g_tab5_$y 7 -previewTab 5 -previewScroll $y $N; done
for t in 1 6 3; do still g_tab$t 7 -previewTab $t $N; done
for p in detail settings prices shopping entrynew path; do still g_$p 7 -previewScreen $p $N; done
stamp "feet light over"
bash preview/publish.sh
look dark
clock 21
for y in 0 350; do still gd_tab0_$y 7 -previewTab 0 -previewScroll $y $N; done
still gd_tab5 7 -previewTab 5 $N
still gd_detail 7 -previewScreen detail $N
look light
clock 13
phone "iPhone SE (3rd generation)"
still gs_warm 20 -previewTab 0 $N
still gs_tab0 7 -previewTab 0 -previewScroll 350 $N
still gs_tab5 7 -previewTab 5 $N
for p in detail settings; do still gs_$p 7 -previewScreen $p $N; done
stamp "feet over"
