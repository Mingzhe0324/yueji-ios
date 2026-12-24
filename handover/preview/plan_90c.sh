# 1.90.0, second batch: the smaller pages and the answer tiles.
look light
clock 13
N="-festivalThemes NO"
still warm 7 -previewTab 0 $N
still d_overview 7 -previewTab 0 $N
still d_overview_scrolled 7 -previewTab 0 -previewScroll 330 $N
still d_ledger_scrolled 7 -previewTab 1 -previewScroll 500 $N
still d_accounts_low 7 -previewTab 5 -previewScroll 700 $N
still d_tools 7 -previewTab 6 $N
still d_friends 7 -previewTab 3 $N
still d_notice 7 -previewScreen notice $N
still d_noticetwice 7 -previewScreen noticetwice $N
still d_noticerefund 7 -previewScreen noticerefund $N
still d_noticeloan 7 -previewScreen noticeloan $N
still d_incoming 7 -previewScreen incoming $N
still d_incomingrepay 7 -previewScreen incomingrepay $N
still d_categories 7 -previewScreen categories $N
still d_rates 7 -previewScreen rates $N
still d_warranties 7 -previewScreen warranties $N
still d_account 7 -previewScreen account $N
still d_forecast 7 -previewScreen forecast $N
still d_scan 7 -previewScreen scan $N
still d_review 7 -previewScreen review $N
bash preview/publish.sh
look dark
still e_accounts_low 7 -previewTab 5 -previewScroll 700 $N
still e_notice 7 -previewScreen notice $N
still e_noticerefund 7 -previewScreen noticerefund $N
still e_tools 7 -previewTab 6 $N
size accessibility-extra-large
still f_notice 7 -previewScreen notice $N
still f_noticerefund 7 -previewScreen noticerefund $N
still f_friends 7 -previewTab 3 $N
still f_transfer 8 -previewScreen transfer $N
size large
look light
bash preview/publish.sh
motion testAnswers
bash preview/publish.sh
motion testDays
bash preview/publish.sh
