# Every festival with its own drawings: on the Overview by day, in full flourish, on the page where one is chosen, by night,
# on the other tabs, and four of them on film.
look light
clock 13
N="-festivalThemes YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES -openingAnimationEnabled NO"
ALL="chineseNewYear hariRaya hariRayaHaji midAutumn deepavali christmas thaipusam wesak kaamatan gawai merdeka malaysiaDay"
still warm 20 -previewTab 0 $N
for f in $ALL; do still l_$f 9 -previewTab 0 -festivalPreview $f $N; done
stamp "festivals by day over"
bash preview/publish.sh
for f in $ALL; do still f_$f 8 -previewTab 0 -festivalPreview $f -previewShow 1.15 $N; done
still page_sky 9 -previewScreen sky -festivalPreview hariRaya $N
still page_sky_b 9 -previewScreen sky -festivalPreview chineseNewYear -previewScroll 760 $N
still page_sky_c 9 -previewScreen sky -festivalPreview deepavali -previewScroll 760 $N
still page_sky_d 9 -previewScreen sky -festivalPreview christmas -previewScroll 760 $N
stamp "festival flourish over"
bash preview/publish.sh
look dark
clock 21
for f in $ALL; do still n_$f 9 -previewTab 0 -festivalPreview $f $N; done
stamp "festivals by night over"
bash preview/publish.sh
look light
clock 13
still t_ledger 9 -previewTab 1 -festivalPreview chineseNewYear $N
still t_tools 9 -previewTab 6 -festivalPreview hariRaya $N
still t_accounts 9 -previewTab 5 -festivalPreview deepavali $N
still t_friends 9 -previewTab 3 -festivalPreview christmas $N
Z=2622
still z_chineseNewYear 9 -previewTab 0 -festivalPreview chineseNewYear $N
still z_hariRaya 9 -previewTab 0 -festivalPreview hariRaya $N
Z=
for f in chineseNewYear hariRaya deepavali merdeka; do film h_$f 9 5 -previewTab 0 -festivalPreview $f -sky.greeted.v1 0 $N; done
stamp "festival films over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still s_warm 25 -previewTab 0 $N
for f in chineseNewYear thaipusam christmas merdeka; do still s_$f 9 -previewTab 0 -festivalPreview $f $N; done
stamp "festivals small over"
bash preview/publish.sh
