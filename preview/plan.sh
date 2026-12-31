# 3.6.0: the usual account, entries without one, the filter by account, Edit on Saved.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still a_entry 16 -previewScreen entrynew $N
for p in without detailwithout filter savededit income receivedincome loan billnew billpage accountspage; do still a_$p 8 -previewScreen $p $N; done
still a_entry2 8 -previewScreen entrynew -previewScroll 300 $N
for y in 900 5000; do still a_acc$y 7 -previewTab 1 -previewScroll $y $N; done
for y in 900 5000; do still a_acc6_$y 7 -previewTab 6 -previewScroll $y $N; done
still a_billnew2 7 -previewScreen billnew -previewScroll 900 $N
still a_about 7 -previewScreen about $N
stamp "light over"
bash preview/publish.sh
look dark
for p in entrynew without detailwithout savededit; do still ad_$p 8 -previewScreen $p $N; done
stamp "dark over"
