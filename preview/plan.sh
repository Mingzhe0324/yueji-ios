# 3.2.0 in the light look: the five tabs from top to bottom, then the pages people open most.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still o1 16 -previewTab 0 $N
still a1 9 -previewTab 5 $N
still l1 9 -previewTab 1 $N
still t1 9 -previewTab 6 $N
still f1 9 -previewTab 3 $N
still e1 9 -previewScreen editor $N
still e2 9 -previewScreen detail $N
bash preview/publish.sh
still o2 9 -previewTab 0 -previewScroll 560 $N
still o3 9 -previewTab 0 -previewScroll 1150 $N
still o4 9 -previewTab 0 -previewScroll 3000 $N
still a2 9 -previewTab 5 -previewScroll 520 $N
still a3 9 -previewTab 5 -previewScroll 3000 $N
still l2 9 -previewTab 1 -previewScroll 560 $N
still f2 9 -previewTab 3 -previewScroll 3000 $N
still t2 9 -previewTab 6 -previewScroll 3000 $N
for p in account friend savings goal bills category review year settings looks health tax trip debts; do still p_$p 8 -previewScreen $p $N; done
for p in account review year health tax trip settings; do still q_$p 8 -previewScreen $p -previewScroll 640 $N; done
stamp "light over"
bash preview/publish.sh
