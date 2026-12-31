# 3.5.0: the forms with named boxes, the visible Hide and cross, and every settings page.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still f_warm 16 -previewTab 0 $N
still f_tab0_350 7 -previewTab 0 -previewScroll 350 $N
still f_tab0_1200 7 -previewTab 0 -previewScroll 1200 $N
still f_tab0_1800 7 -previewTab 0 -previewScroll 1800 $N
for p in parkdetail refund pricescan networth tax claimpage; do still f_$p 7 -previewScreen $p $N; done
for p in parkdetail tax claimpage networth detail; do still f_${p}_b 7 -previewScreen $p -previewScroll 640 $N; done
stamp "forms over"
bash preview/publish.sh
for p in looks backups about notify ai categories automation protect export screenshots scan scanned parking parked invest stockpage guides moments income transferform billform addaccount editaccount category story goalnew tripnew debts; do still f_$p 7 -previewScreen $p $N; done
stamp "settings over"
