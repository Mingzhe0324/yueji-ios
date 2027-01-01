# 3.7.0 dark, in Malay and Chinese, and on a small phone.
look dark
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still bd_sum 18 -previewScreen sumentry $N
for p in selectticked withoutticked; do still bd_$p 8 -previewScreen $p $N; done
still bd_tab0_350 8 -previewTab 0 -previewScroll 350 $N
look light
still bm_sum 12 -previewScreen sumentry -previewTyped "1250.50+889.90" -appLanguage ms $N
still bm_selectticked 8 -previewScreen selectticked -appLanguage ms $N
still bz_selectticked 8 -previewScreen selectticked -appLanguage zh-Hans $N
stamp "dark over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still bs_sum 18 -previewScreen sumentry -previewTyped "1250.50+889.90" -appLanguage ms $N
still bs_selectticked 8 -previewScreen selectticked $N
stamp "small over"
