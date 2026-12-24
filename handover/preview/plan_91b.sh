# 1.91.0, second build: friends as faces, the bill form, the messages after saving, the guide again, and the cut f.
look light
clock 13
N="-festivalThemes NO"
still warm 7 -previewTab 0 $N
Z=1700
still x_flab 6 -previewScreen flab $N
for i in 1 3 4; do still wall$i 6 -previewScreen guidewall -previewStep $i $N; done
bash preview/publish.sh
Z=1300
still b_settleentry 7 -previewScreen settleentry $N
still b_received 7 -previewScreen received $N
still b_loan 7 -previewScreen loan $N
still b_returnmoney 6 -previewScreen returnmoney $N
still b_incomingrepay 6 -previewScreen incomingrepay $N
still b_noticefriend 6 -previewScreen noticefriend $N
still b_billnew 7 -previewScreen billnew $N
still b_guide 6 -previewScreen guide $N
still b_shots 6 -previewScreen screenshots $N
still b_scanned 7 -previewScreen scanned $N
still b_paysplit 6 -previewScreen paysplit $N
bash preview/publish.sh
look dark
still d_received 7 -previewScreen received $N
still d_settleentry 6 -previewScreen settleentry $N
still d_billnew 7 -previewScreen billnew $N
still d_topic 6 -previewScreen guidetopic -previewTopic ledger -previewStep 1 $N
look light
size accessibility-extra-large
still f_received 7 -previewScreen received $N
still f_settleentry 6 -previewScreen settleentry $N
still f_billnew 7 -previewScreen billnew $N
still f_scanned 7 -previewScreen scanned $N
size large
bash preview/publish.sh
motion testGuide
bash preview/publish.sh
motion testSaved
bash preview/publish.sh
motion testFriendForms
motion testBill
profile testOpenForm 45
bash preview/publish.sh
units
bash preview/publish.sh
