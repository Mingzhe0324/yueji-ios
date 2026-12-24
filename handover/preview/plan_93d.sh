# 1.93.0, final files: pictures of what changed, unit tests, a settlement's page, the icon's shortcuts and the widget's link, the walkthrough.
N="-festivalThemes NO"
look light
clock 13
for s in kinds savings bills about detail settle; do still n_$s 6 -previewScreen $s $N; done
still n_about2 6 -previewScreen about -previewScroll 700 $N
bash preview/publish.sh
units
bash preview/publish.sh
motion testSettleOnPage
motion testIconShortcuts
bash preview/publish.sh
walk
