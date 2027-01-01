# 3.8.0: Net worth with logos, categories with this month's amounts, the form for a category of one's own.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still d_networth 18 -previewScreen networth $N
still d_categories 8 -previewScreen categories $N
still d_catnew 8 -previewScreen categorynew $N
still d_catnewms 8 -previewScreen categorynew -appLanguage ms $N
look dark
for p in networth categories categorynew; do still dd_$p 8 -previewScreen $p $N; done
look light
phone "iPhone SE (3rd generation)"
for p in networth categorynew; do still ds_$p 12 -previewScreen $p -appLanguage ms $N; done
stamp "pages over"
