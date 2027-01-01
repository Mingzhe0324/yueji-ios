# 3.8.0: review, forecast, dates without the year, entry details, and the two fixes.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still e_review 18 -previewScreen review $N
still e_forecast 8 -previewScreen forecast $N
still e_networth 8 -previewScreen networth $N
still e_catnew 8 -previewScreen categorynew $N
still e_detail 8 -previewScreen detail $N
still e_friends 8 -previewTab 3 -previewScroll 500 $N
still e_bills 8 -previewScreen bills $N
still e_claims 8 -previewScreen claims $N
still e_reviewms 8 -previewScreen review -appLanguage ms $N
still e_forecastzh 8 -previewScreen forecast -appLanguage zh $N
look dark
for p in review forecast detail networth; do still ed_$p 8 -previewScreen $p $N; done
look light
phone "iPhone SE (3rd generation)"
for p in review forecast detail; do still es_$p 12 -previewScreen $p -appLanguage ms $N; done
stamp "pages over"
