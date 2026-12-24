# 1.95.0: the new look by day and by night, on the tabs and on inner pages.
N="-festivalThemes NO"
look light
clock 13
still a_warm 7 -previewTab 0 $N
still a_over 7 -previewTab 0 $N
still a_ledger 5 -previewTab 1 $N
still a_accounts 6 -previewTab 5 $N
bash preview/publish.sh
still a_tools 5 -previewTab 6 $N
still a_friends 5 -previewTab 3 $N
still a_editor 6 -previewScreen editor $N
still a_account 5 -previewScreen account $N
still a_savings 5 -previewScreen savings $N
still a_about 5 -previewScreen about $N
still a_xmas 6 -previewTab 0
bash preview/publish.sh
look dark
clock 21
still b_over 7 -previewTab 0 $N
still b_ledger 5 -previewTab 1 $N
still b_accounts 6 -previewTab 5 $N
still b_editor 6 -previewScreen editor $N
still b_savings 5 -previewScreen savings $N
still b_xmas 6 -previewTab 0
bash preview/publish.sh
