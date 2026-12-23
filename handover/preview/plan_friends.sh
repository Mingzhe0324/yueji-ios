# Friends, settling, in light, dark and accessibility size.
look light
clock 13
N="-festivalThemes NO"
still a1_friends 5 -previewTab 3 $N
still a2_friends_low 6 -previewTab 3 -previewScroll 700 $N
still a3_amy 5 -previewScreen friend $N
still a4_chong 5 -previewScreen chong $N
still a5_chong_low 6 -previewScreen chong -previewScroll 600 $N
still a6_ben 5 -previewScreen ben $N
still a7_settle 5 -previewScreen settle $N
still a8_settleamy 5 -previewScreen settleamy $N
still a9_review 5 -previewScreen settlereview $N
still a10_repay 5 -previewScreen repay $N
still a11_splits 5 -previewScreen splits $N
look dark
still b1_friends 5 -previewTab 3 $N
still b2_chong 5 -previewScreen chong $N
still b3_settle 5 -previewScreen settle $N
still b4_review 5 -previewScreen settlereview $N
look light
size accessibility-extra-large
still c1_friends 5 -previewTab 3 $N
still c2_chong 5 -previewScreen chong $N
still c3_settle 5 -previewScreen settle $N
still c4_review 5 -previewScreen settlereview $N
size large
bash preview/publish.sh
units
