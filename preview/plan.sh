# 3.13.2: deposits that renew by themselves.
look light
clock 12
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -previewAuto YES"
still c_form 10 -previewScreen worthfd -previewScroll 480 -appLanguage en $N
still c_page 10 -previewScreen worthpage -previewRenewed YES -appLanguage en $N
still c_zform 8 -previewScreen worthfd -previewScroll 480 -appLanguage zh $N
still c_zpage 8 -previewScreen worthpage -appLanguage zh $N
still c_epf 10 -previewScreen epfpage -appLanguage en $N
still c_epfform 10 -previewScreen epfform -previewScroll 480 -appLanguage en $N
still c_zepfform 8 -previewScreen epfform -previewScroll 480 -appLanguage zh $N
look dark
still c_dpage 8 -previewScreen worthpage -previewRenewed YES -appLanguage en $N
look light
phone "iPhone SE (3rd generation)"
still c_sform 10 -previewScreen worthfd -previewScroll 520 -appLanguage ms $N
still c_spage 10 -previewScreen worthpage -previewRenewed YES -appLanguage ms $N
still c_sepf 10 -previewScreen epfpage -appLanguage ms $N
stamp "pages over"
