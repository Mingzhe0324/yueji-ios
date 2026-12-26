# Every corner, light, part 1: the tabs, the charts, accounts, friends and everything that is kept.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
G="-previewPages YES $N"
P="-previewScope preview $N"
still tab0 20 -previewTab 0 $N
for t in 1 6 5 3; do still tab$t 8 -previewTab $t $N; done
still tab0_b 8 -previewTab 0 -previewScroll 560 $N
still tab0_c 8 -previewTab 0 -previewScroll 1150 $N
still tab0_d 8 -previewTab 0 -previewScroll 3000 $N
still tab1_b 8 -previewTab 1 -previewScroll 560 $N
still tab6_b 8 -previewTab 6 -previewScroll 3000 $N
still tab5_b 8 -previewTab 5 -previewScroll 520 $N
still tab5_c 8 -previewTab 5 -previewScroll 3000 $N
still tab3_b 8 -previewTab 3 -previewScroll 3000 $N
stamp "tabs over"
bash preview/publish.sh
for s in review year category compare forecast health networth upcoming budgetsaved friendspending fuel tax taxsum car export months; do still $s 7 -previewScreen $s $G; done
for s in review year category compare health networth forecast car; do still ${s}_b 7 -previewScreen $s -previewScroll 640 $G; done
still review_c 7 -previewScreen review -previewScroll 1600 $G
still year_c 7 -previewScreen year -previewScroll 1600 $G
stamp "charts over"
bash preview/publish.sh
for s in account friend chong settle settleamy splits netsettle noticefriend inbox incoming notice noticeincome noticerefund recorded allocate statement travel trip tripahead tripempty savings goal challenges debts warranties claims shopping rates; do still $s 7 -previewScreen $s $G; done
for s in account friend settle trip goal incoming notice challenges debts; do still ${s}_b 7 -previewScreen $s -previewScroll 640 $G; done
stamp "records over"
bash preview/publish.sh
for s in prices priceitem parking parked parkdetail invest stock stockpage stockstart stockcompare stockhistory stockcover stockscan stockchat; do still $s 8 -previewScreen $s $P; done
for s in parked invest stock stockpage stockstart; do still ${s}_b 8 -previewScreen $s -previewScroll 640 $P; done
stamp "stocks over"
bash preview/publish.sh
