# 1.90.0, first batch: pictures.
look light
clock 13
N="-festivalThemes NO"
still warm 7 -previewTab 0 $N
still a_overview 7 -previewTab 0 $N
still a_overview_scrolled 7 -previewTab 0 -previewScroll 330 $N
still a_overview_hard 7 -previewTab 0 -previewScroll 330 -previewHardEdge YES $N
still a_overview_low 7 -previewTab 0 -previewScroll 900 $N
still a_festival 7 -previewTab 0
still a_ledger 7 -previewTab 1 $N
still a_ledger_scrolled 7 -previewTab 1 -previewScroll 500 $N
still a_ledger_hard 7 -previewTab 1 -previewScroll 500 -previewHardEdge YES $N
still a_accounts 7 -previewTab 5 $N
still a_accounts_low 7 -previewTab 5 -previewScroll 700 $N
still a_friends 7 -previewTab 3 $N
still a_tools 7 -previewTab 6 $N
still a_transfer 8 -previewScreen transfer $N
still a_transferedit 8 -previewScreen transferedit $N
still a_transferentry 8 -previewScreen transferentry $N
still a_travel 7 -previewScreen travel $N
bash preview/publish.sh
look dark
still b_overview 7 -previewTab 0 $N
still b_overview_scrolled 7 -previewTab 0 -previewScroll 330 $N
still b_overview_hard 7 -previewTab 0 -previewScroll 330 -previewHardEdge YES $N
still b_ledger 7 -previewTab 1 $N
still b_accounts_low 7 -previewTab 5 -previewScroll 700 $N
still b_friends 7 -previewTab 3 $N
still b_transfer 8 -previewScreen transfer $N
size accessibility-extra-large
still c_ledger 7 -previewTab 1 $N
still c_friends 7 -previewTab 3 $N
still c_accounts_low 7 -previewTab 5 -previewScroll 1200 $N
still c_transfer 8 -previewScreen transfer $N
size large
look light
bash preview/publish.sh
motion testDays
bash preview/publish.sh
