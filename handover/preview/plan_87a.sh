look light
clock 13
N="-festivalThemes NO"
still g1_spending 5 -previewScreen friendspending $N
still g2_year 6 -previewScreen year -previewScroll 900 $N
look dark
still g3_spending 5 -previewScreen friendspending $N
look light
size accessibility-extra-large
still g4_spending 5 -previewScreen friendspending $N
size large
bash preview/publish.sh
motion testInsightsEnd
bash preview/publish.sh
units
