# Pictures of 1.99.0 for the before-and-now page: the same sample ledger as in the pictures of 1.98.0.
look light
clock 13
N="-previewStill YES -moon.greeted.v1 YES"
F="-festivalThemes NO $N"
S="-screenshotSample NO -previewSeed YES -previewRun 12"
still p_warm 14 -previewTab 0 $F
film f_greet 24 4 $S -festivalThemes NO -moon.greeted.v1 NO
bash preview/publish.sh
still p_overview 9 -previewTab 0 $F
still p_path 8 $S -previewScreen path $F
still p_christmas 9 -previewTab 0 $N
bash preview/publish.sh
look dark
clock 21
still p_nwarm 9 -previewTab 0 $F
still p_night 8 -previewTab 0 $F
still p_naccounts 8 -previewTab 5 $F
still p_nledger 8 -previewTab 1 $F
still p_npath 8 $S -previewScreen path $F
look light
bash preview/publish.sh
clock 13
motion testWidget
bash preview/publish.sh
# What the living moon costs while nothing happens, against the same page standing still.
profile testIdle 12
bash preview/publish.sh
profile testIdleStill 12
bash preview/publish.sh
