# 1.92.0, second build: income on one page, plain type names, category row, Split offer; the pages in Malay and Chinese too.
look light
clock 13
N="-festivalThemes NO"
still warm 7 -previewTab 0 $N
Z=1300
still e_entry 7 -previewScreen entrynew $N
still e_received 7 -previewScreen received $N
still e_income 7 -previewScreen receivedincome $N
still e_allowance 7 -previewScreen receivedallowance $N
still e_loan 7 -previewScreen loan $N
still e_settleentry 6 -previewScreen settleentry $N
still e_transfer 6 -previewScreen transferentry $N
still e_billnew 7 -previewScreen billnew $N
still e_friends 6 -previewTab 3 $N
still e_friends_low 7 -previewTab 3 -previewScroll 420 $N
still e_about 6 -previewScreen about $N
still e_scanned 7 -previewScreen scanned $N
bash preview/publish.sh
motion testIncome
bash preview/publish.sh
motion testSplitOffer
bash preview/publish.sh
look dark
still d_received 7 -previewScreen received $N
still d_income 7 -previewScreen receivedincome $N
still d_friends 6 -previewTab 3 $N
look light
size accessibility-extra-large
still f_income 7 -previewScreen receivedincome $N
still f_billnew 7 -previewScreen billnew $N
still f_friends 6 -previewTab 3 $N
size large
bash preview/publish.sh
for l in ms zh-Hans; do
for t in 0 1 6 5 3; do still l_${l}_tab$t 5 -previewTab $t $N -appLanguage $l; done
for s in entrynew received receivedincome loan settleentry transferentry billnew guide settings about settle; do still l_${l}_$s 6 -previewScreen $s $N -appLanguage $l; done
bash preview/publish.sh
done
motion testFriendForms
bash preview/publish.sh
units
bash preview/publish.sh
