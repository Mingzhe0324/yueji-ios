# The pages changed since the first pass, in light; then dark, part 1: tabs, charts, records.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
G="-previewPages YES $N"
P="-previewScope preview $N"
still warm 20 -previewTab 0 $N
for s in review year compare upcoming months detail allocate debts challenges rates inbox savings; do still n_$s 7 -previewScreen $s $G; done
for s in review year debts challenges compare; do still n_${s}_b 7 -previewScreen $s -previewScroll 640 $G; done
for s in priceitem stockpage stockstart stockscan stock prices; do still n_$s 8 -previewScreen $s $P; done
for s in priceitem stockpage stockstart; do still n_${s}_b 8 -previewScreen $s -previewScroll 640 $P; done
still n_stockpage_c 8 -previewScreen stockpage -previewScroll 1300 $P
stamp "changed over"
bash preview/publish.sh
look dark
for t in 0 1 6 5 3; do still d_tab$t 8 -previewTab $t $N; done
still d_tab0_b 8 -previewTab 0 -previewScroll 560 $N
still d_tab0_c 8 -previewTab 0 -previewScroll 1150 $N
still d_tab0_d 8 -previewTab 0 -previewScroll 3000 $N
still d_tab6_b 8 -previewTab 6 -previewScroll 3000 $N
still d_tab5_b 8 -previewTab 5 -previewScroll 520 $N
for s in review year category compare forecast health networth upcoming budgetsaved fuel tax car months; do still d_$s 7 -previewScreen $s $G; done
for s in review year category networth; do still d_${s}_b 7 -previewScreen $s -previewScroll 640 $G; done
stamp "dark charts over"
bash preview/publish.sh
for s in account friend settle splits netsettle inbox incoming notice allocate statement trip savings goal challenges debts warranties claims shopping rates; do still d_$s 7 -previewScreen $s $G; done
stamp "dark records over"
bash preview/publish.sh
for s in prices priceitem parking parked parkdetail invest stock stockpage stockstart stockcompare stockchat; do still d_$s 8 -previewScreen $s $P; done
stamp "dark stocks over"
bash preview/publish.sh
