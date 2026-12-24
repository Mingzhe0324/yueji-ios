# The colour blooms over a chosen tile: pictures of every place with tiles, then the recordings of the sheet and of a goal and a bill.
N="-festivalThemes NO"
look light
clock 13
for s in kinds editor income incoming splitnew; do still t_$s 6 -previewScreen $s $N; done
look dark
for s in kinds editor income; do still t_dark_$s 6 -previewScreen $s $N; done
look light
bash preview/publish.sh
motion testKinds
bash preview/publish.sh
motion testQuickIncome
motion testPlans
bash preview/publish.sh
