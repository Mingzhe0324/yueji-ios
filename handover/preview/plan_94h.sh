# 1.94.0, the files that ship: the tapped day's heading, the Ledger's headings, What's new, the unit tests.
N="-festivalThemes NO"
look light
clock 13
still z_warm 7 -previewTab 0 $N
still z_ledger 6 -previewTab 1 $N
still z_about 6 -previewScreen about $N
bash preview/publish.sh
motion testTripBars
bash preview/publish.sh
units
bash preview/publish.sh
look dark
still z_trip_dark 6 -previewScreen trip $N
still z_ledger_dark 6 -previewTab 1 $N
bash preview/publish.sh
