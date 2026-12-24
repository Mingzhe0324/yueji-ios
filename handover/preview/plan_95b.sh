# 1.95.0, second build: final colours, softer festivals, the tilt held still, charts, by day and by night.
N="-festivalThemes NO"
look light
clock 13
still a_warm 7 -previewTab 0 $N
still a_over 7 -previewTab 0 $N
still a_ledger 6 -previewTab 1 $N
still a_accounts 7 -previewTab 5 -previewTiltX 0.45 -previewTiltY 0.1 $N
still a_account 6 -previewScreen account -previewTiltX 0.6 -previewTiltY 0.3 $N
bash preview/publish.sh
still a_friends 5 -previewTab 3 $N
still a_category 7 -previewScreen category $N
still a_year 7 -previewScreen year $N
still a_tools 5 -previewTab 6 $N
still a_settings 5 -previewScreen settings $N
still a_xmas 7 -previewTab 0
bash preview/publish.sh
look dark
clock 21
still b_over 7 -previewTab 0 $N
still b_xmas 7 -previewTab 0
still b_account 6 -previewScreen account -previewTiltX -0.6 -previewTiltY -0.3 $N
still b_accounts 7 -previewTab 5 -previewTiltX -0.35 $N
bash preview/publish.sh
still b_category 7 -previewScreen category $N
still b_friends 5 -previewTab 3 $N
still b_tools 5 -previewTab 6 $N
still b_opening 1.4 -previewScreen opening $N
bash preview/publish.sh
