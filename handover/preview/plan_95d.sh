# 1.95.0: the dark sky through the day.
N="-festivalThemes NO"
look dark
clock 13
still d_warm 7 -previewTab 0 $N
still d_noon 6 -previewTab 0 $N
still d_noon_category 6 -previewScreen category $N
clock 7
still d_morning 6 -previewTab 0 $N
bash preview/publish.sh
clock 18
still d_evening 6 -previewTab 0 $N
still d_evening_ledger 6 -previewTab 1 $N
clock 21
still d_night 6 -previewTab 0 $N
still d_night_accounts 6 -previewTab 5 $N
still d_night_ledger 6 -previewTab 1 $N
bash preview/publish.sh
units
bash preview/publish.sh
