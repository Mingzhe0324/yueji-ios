# 1.96.0: the widgets by day and by night, in three languages.
look light
clock 13
still w_day 6 -previewScreen widgets -appLanguage en
still w_day_zh 5 -previewScreen widgets -appLanguage zh
still w_day_ms 5 -previewScreen widgets -appLanguage ms
look dark
still w_night 5 -previewScreen widgets -appLanguage en
bash preview/publish.sh
units
bash preview/publish.sh
