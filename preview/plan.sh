# 3.12.0: the AltStore reminder and the search on Tools.
look light
clock 12
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still r_ok 18 -previewScreen signing -previewSigning 5 -appLanguage en $N
still r_due 8 -previewScreen signing -previewSigning 1 -appLanguage zh $N
still r_ask 8 -previewScreen signing -previewSigning -1 -appLanguage en $N
still r_settings 8 -previewScreen settings -previewSigning 2 -previewScroll 400 -appLanguage en $N
still r_over 8 -previewTab 0 -previewSigning 1 -previewScroll 60 -appLanguage en $N
still r_tools 8 -previewTab 6 -previewSigning 5 -appLanguage en $N
still r_found 8 -previewScreen found -previewQuery save -previewSigning 5 -appLanguage en $N
still r_none 8 -previewScreen found -previewQuery zzz -previewSigning 5 -appLanguage zh $N
look dark
still r_dark 8 -previewScreen signing -previewSigning 2 -appLanguage en $N
still r_darktools 8 -previewTab 6 -previewSigning 5 -appLanguage zh $N
look light
phone "iPhone SE (3rd generation)"
still rs_due 12 -previewScreen signing -previewSigning 1 -appLanguage ms $N
still rs_over 12 -previewTab 0 -previewSigning 2 -previewScroll 60 -appLanguage ms $N
still rs_tools 12 -previewTab 6 -previewSigning 5 -appLanguage ms $N
stamp "pages over"
