# 1.90.0: who gets a tap in a list row, and the Friends page with its two buttons per row.
look light
clock 13
N="-festivalThemes NO"
still warm 7 -previewTab 0 $N
still d_friends 7 -previewTab 3 $N
still d_noticetwice 7 -previewScreen noticetwice $N
size accessibility-extra-large
still f_friends 7 -previewTab 3 $N
still f_noticerefund 7 -previewScreen noticerefund $N
size large
bash preview/publish.sh
motion testTaps
bash preview/publish.sh
