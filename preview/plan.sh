# The festivals once more: every head with its three things, the flag before the fireworks, the long greetings with the sky at its full size, Deepavali's sparkles, and the festivals on the star path.
look light
clock 13
N="-festivalThemes YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES -openingAnimationEnabled NO"
still warm 20 -previewTab 0 $N
for f in hariRayaHaji kaamatan gawai merdeka malaysiaDay deepavali hariRaya christmas; do still l_$f 9 -previewTab 0 -festivalPreview $f $N; done
for f in merdeka malaysiaDay; do for at in 0.7 1.15 1.7; do still f_${f}_$at 8 -previewTab 0 -festivalPreview $f -previewShow $at $N; done; done
for f in chineseNewYear hariRayaHaji kaamatan; do still name_$f 9 -previewTab 0 -festivalPreview $f -previewCloud in -previewName "Alexandra Tan" $N; done
still name_day 9 -previewTab 0 -previewCloud in -previewName "Alexandra Tan" -festivalThemes NO -yearStory.offered.v1 2026+ -moon.greeted.v1 YES -openingAnimationEnabled NO
stamp "long greetings over"
bash preview/publish.sh
units SkyTests DailyStarsTests MoneyPlanningTests
stamp "their tests over"
bash preview/publish.sh
look light
clock 13
still path 14 -previewScreen path $N
still path_plain 9 -previewScreen path -festivalThemes NO -yearStory.offered.v1 2026+ -openingAnimationEnabled NO
Z=2622
still path_z 9 -previewScreen path $N
Z=
still path_01 9 -previewScreen path -previewPathMonth 2027-01 $N
still path_01b 9 -previewScreen path -previewPathMonth 2027-01 -previewScroll 2076 $N
still path_02 9 -previewScreen path -previewPathMonth 2027-02 -previewScroll 260 $N
still path_03 9 -previewScreen path -previewPathMonth 2026-03 -previewScroll 1764 $N
still path_05 9 -previewScreen path -previewPathMonth 2026-05 -previewScroll 2652 $N
still path_08 9 -previewScreen path -previewPathMonth 2026-08 -previewScroll 3140 $N
still path_11 9 -previewScreen path -previewPathMonth 2026-11 -previewScroll 572 $N
look dark
clock 21
still dark_path_02 9 -previewScreen path -previewPathMonth 2027-02 -previewScroll 260 $N
still dark_path_05 9 -previewScreen path -previewPathMonth 2026-05 -previewScroll 2652 $N
still dark_path 9 -previewScreen path $N
stamp "star path over"
bash preview/publish.sh
look light
clock 13
still t_ledger 9 -previewTab 1 -festivalPreview chineseNewYear $N
still t_tools 9 -previewTab 6 -festivalPreview hariRaya $N
still t_accounts 9 -previewTab 5 -festivalPreview deepavali $N
still t_friends 9 -previewTab 3 -festivalPreview malaysiaDay $N
for f in merdeka chineseNewYear; do film h_$f 9 5 -previewTab 0 -festivalPreview $f -sky.greeted.v1 0 $N; done
stamp "festival films over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still s_warm 25 -previewTab 0 $N
for f in chineseNewYear thaipusam christmas merdeka malaysiaDay kaamatan gawai; do still s_$f 9 -previewTab 0 -festivalPreview $f $N; done
still s_path 9 -previewScreen path $N
stamp "festivals small over"
bash preview/publish.sh
