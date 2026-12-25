# 2.0.0: the year's story, scene by scene, and its card on the Overview.
look light
clock 13
N="-festivalThemes NO -previewYear 1"
still y_overview 14 -previewTab 0 $N
S="-previewScreen scene"
still y_open1 6 $S -previewScene opening -previewAt 1.9 $N
still y_open2 5 $S -previewScene opening -previewAt 3.35 $N
still y_open3 5 $S -previewScene opening -previewAt 5 $N
bash preview/publish.sh
still y_total1 5 $S -previewScene total -previewAt 1.7 $N
still y_total2 5 $S -previewScene total -previewAt 5.2 $N
still y_month1 5 $S -previewScene month -previewAt 0.45 $N
still y_month2 5 $S -previewScene month -previewAt 2 $N
still y_cat1 5 $S -previewScene category -previewAt 1.3 $N
still y_cat2 5 $S -previewScene category -previewAt 4.6 $N
still y_place1 5 $S -previewScene place -previewAt 1.3 $N
still y_place2 5 $S -previewScene place -previewAt 4 $N
bash preview/publish.sh
still y_big1 5 $S -previewScene biggest -previewAt 1.05 $N
still y_big2 5 $S -previewScene biggest -previewAt 1.45 $N
still y_big3 5 $S -previewScene biggest -previewAt 3.6 $N
still y_calm 5 $S -previewScene calm -previewAt 3.6 $N
still y_stars1 5 $S -previewScene stars -previewAt 1.6 $N
still y_stars2 5 $S -previewScene stars -previewAt 5 $N
still y_close 5 $S -previewScene closing -previewAt 2.4 $N
still y_poster 6 -previewScreen poster $N
bash preview/publish.sh
still y_go1 5 $S -previewScene total -previewFrom opening -previewAt 0.45 $N
still y_go2 5 $S -previewScene category -previewFrom month -previewAt 0.45 $N
still y_go3 5 $S -previewScene place -previewFrom category -previewAt 0.5 $N
still y_go4 5 $S -previewScene biggest -previewFrom place -previewAt 0.45 $N
still y_go5 5 $S -previewScene calm -previewFrom biggest -previewAt 0.45 $N
still y_go6 5 $S -previewScene stars -previewFrom calm -previewAt 0.5 $N
bash preview/publish.sh
film y_film1 26 2 -previewScreen story $N
bash preview/publish.sh
FROM=24 film y_film2 64 1.2 -previewScreen story $N
bash preview/publish.sh
