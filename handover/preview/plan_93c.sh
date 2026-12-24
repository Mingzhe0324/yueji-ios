# 1.93.0, second build: shortcuts on the icon, unit tests.
N="-festivalThemes NO"
look light
clock 13
still l_kinds 6 -previewScreen kinds $N
bash preview/publish.sh
motion testIconShortcuts
bash preview/publish.sh
units
bash preview/publish.sh
motion testKinds
motion testQuickIncome
bash preview/publish.sh
