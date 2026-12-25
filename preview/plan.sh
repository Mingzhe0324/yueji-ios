# 2.0.0: the story at night, in Chinese and Malay, with hidden amounts, short years, large text, less motion, and on a small phone.
look dark
clock 21
N="-festivalThemes NO -previewYear 1"
S="-previewScreen scene"
still z_over 14 -previewTab 0 $N
still z_hidden_total 6 $S -previewScene total -previewAt 5.2 -previewHidden YES $N
still z_hidden_cat 5 $S -previewScene category -previewAt 4.8 -previewHidden YES $N
still z_october 5 $S -previewScene total -previewAt 4 -festivalThemes NO -previewYear 10
still z_october2 5 $S -previewScene month -previewAt 2.4 -festivalThemes NO -previewYear 10
still z_december 5 $S -previewScene total -previewAt 4 -festivalThemes NO -previewYear 12
bash preview/publish.sh
for l in zh ms; do
  still z_over_$l 7 -previewTab 0 $N -appLanguage $l
  still z_open_$l 5 $S -previewScene opening -previewAt 5 $N -appLanguage $l
  still z_total_$l 5 $S -previewScene total -previewAt 5.4 $N -appLanguage $l
  still z_cat_$l 5 $S -previewScene category -previewAt 4.8 $N -appLanguage $l
  still z_place_$l 5 $S -previewScene place -previewAt 4 $N -appLanguage $l
  still z_big_$l 5 $S -previewScene biggest -previewAt 3.6 $N -appLanguage $l
  still z_stars_$l 5 $S -previewScene stars -previewAt 5 $N -appLanguage $l
  still z_close_$l 5 $S -previewScene closing -previewAt 2.4 $N -appLanguage $l
  still z_poster_$l 6 -previewScreen poster $N -appLanguage $l
  bash preview/publish.sh
done
film z_still 17 1.5 -previewScreen story -playfulAnimations NO $N
bash preview/publish.sh
size accessibility-extra-large
still z_big_over 7 -previewTab 0 $N
still z_big_total 5 $S -previewScene total -previewAt 5.4 $N
still z_big_stars 5 $S -previewScene stars -previewAt 5 $N
still z_big_close 5 $S -previewScene closing -previewAt 2.4 $N
size large
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
look light
still se_over 16 -previewTab 0 $N
for c in "opening 5" "total 5.4" "month 2.4" "category 4.8" "place 4" "biggest 3.6" "calm 3.8" "stars 5" "closing 2.4"; do set -- $c; still se_$1 5 $S -previewScene $1 -previewAt $2 $N; done
bash preview/publish.sh
