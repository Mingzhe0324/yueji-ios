# 1.94.0, the files that ship: the trip's page, a tap on a day's bar, a whole trip, the unit tests.
N="-festivalThemes NO"
look light
clock 13
still y_warm 7 -previewTab 0 $N
still y_trip 6 -previewScreen trip $N
still y_tripentry 6 -previewScreen tripentry $N
bash preview/publish.sh
motion testTripBars
bash preview/publish.sh
motion testTrip
bash preview/publish.sh
units
bash preview/publish.sh
