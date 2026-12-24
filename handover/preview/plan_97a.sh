
# 1.97.0: the bank cards after the fix, then 1.94.0's colours and font on every tab, by day and by night.
look light
clock 13
motion testCards
bash preview/publish.sh
N="-festivalThemes NO"
still a_warm 7 -previewTab 0 $N
still a_over 7 -previewTab 0 $N
still a_ledger 5 -previewTab 1 $N
still a_tools 5 -previewTab 6 $N
still a_accounts 6 -previewTab 5 $N
still a_friends 5 -previewTab 3 $N
still a_xmas 6 -previewTab 0
still a_account 5 -previewScreen account $N
still a_review 5 -previewScreen review $N
still a_car 5 -previewScreen car $N
still a_category 5 -previewScreen category $N
still a_editor 6 -previewScreen editor $N
still a_about 5 -previewScreen about $N
still a_widgets 5 -previewScreen widgets $N
bash preview/publish.sh
look dark
clock 21
still b_over 7 -previewTab 0 $N
still b_ledger 5 -previewTab 1 $N
still b_accounts 6 -previewTab 5 $N
still b_friends 5 -previewTab 3 $N
still b_tools 5 -previewTab 6 $N
still b_xmas 6 -previewTab 0
still b_account 5 -previewScreen account $N
still b_widgets 5 -previewScreen widgets $N
clock 13
still c_over 7 -previewTab 0 $N
bash preview/publish.sh
