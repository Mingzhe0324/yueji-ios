# 1.91.0: the guide's pictures, its pages, the new payment and split pages, then where the entry form's time goes.
look light
clock 13
N="-festivalThemes NO"
still warm 7 -previewTab 0 $N
Z=1700
for i in 0 1 2 3 4 5 6 7; do still wall$i 6 -previewScreen guidewall -previewStep $i $N; done
bash preview/publish.sh
Z=1300
still g_list 7 -previewScreen guide $N
still g_first 6 -previewScreen guide $N -completedUsageGuide NO
still g_expense0 6 -previewScreen guidetopic -previewTopic expense -previewStep 0 $N
still g_expense1 6 -previewScreen guidetopic -previewTopic expense -previewStep 1 $N
still g_pay2 6 -previewScreen guidetopic -previewTopic applePay -previewStep 2 $N
bash preview/publish.sh
still n_over 6 -previewTab 0 $N
still n_detail 6 -previewScreen detail2 $N
still n_paysplit 6 -previewScreen paysplit $N
still n_scanned 7 -previewScreen scanned $N
still n_dupes 6 -previewScreen duplicatesfull $N
still n_alldone 6 -previewScreen duplicates $N
still n_shots 6 -previewScreen screenshots $N
still n_notify 6 -previewScreen notify $N
still n_auto 6 -previewScreen automation $N
still n_backup 6 -previewScreen backup $N
bash preview/publish.sh
look dark
still d_wall0 6 -previewScreen guidewall -previewStep 0 $N
still d_wall3 6 -previewScreen guidewall -previewStep 3 $N
still d_list 6 -previewScreen guide $N
still d_detail 6 -previewScreen detail2 $N
still d_scanned 7 -previewScreen scanned $N
look light
size accessibility-extra-large
still f_list 7 -previewScreen guide $N
still f_topic 6 -previewScreen guidetopic -previewTopic expense -previewStep 1 $N
still f_detail 6 -previewScreen detail2 $N
still f_paysplit 6 -previewScreen paysplit $N
still f_scanned 7 -previewScreen scanned $N
still f_dupes 6 -previewScreen duplicatesfull $N
size large
bash preview/publish.sh
profile testOpenForm 45
bash preview/publish.sh
units
bash preview/publish.sh
