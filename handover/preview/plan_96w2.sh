# 1.96.0: the widgets by day and by night in three languages, and the guide's picture of one.
look light
clock 13
still w_day 6 -previewScreen widgets -appLanguage en
still w_day_zh 5 -previewScreen widgets -appLanguage zh
still w_guide 5 -previewScreen guidetopic -previewTopic widget -appLanguage en
look dark
still w_night 5 -previewScreen widgets -appLanguage en
still w_night_ms 5 -previewScreen widgets -appLanguage ms
still w_guide_night 5 -previewScreen guidetopic -previewTopic widget -appLanguage en
bash preview/publish.sh
units
bash preview/publish.sh
