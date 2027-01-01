# 3.7.0: long sums and the bar above the keys, again.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still c_sum 18 -previewScreen sumentry $N
still c_sumlong 12 -previewScreen sumentry -previewTyped "3*14.50+128.90+7.20" $N
still c_ms 12 -previewScreen sumentry -previewTyped "1250.50+889.90" -appLanguage ms $N
still c_zh 12 -previewScreen sumentry -previewTyped "12500.50+889.90" -appLanguage zh $N
still c_one 12 -previewScreen sumentry -previewTyped "12500.50" $N
still c_transfer 12 -previewScreen sumtransfer $N
still c_select 8 -previewScreen selectticked $N
look dark
still c_dark 12 -previewScreen sumentry $N
still c_darkms 12 -previewScreen sumentry -previewTyped "1250.50+889.90" -appLanguage ms $N
look light
phone "iPhone SE (3rd generation)"
still cs_ms 18 -previewScreen sumentry -previewTyped "1250.50+889.90" -appLanguage ms $N
still cs_transfer 12 -previewScreen sumtransfer -previewTyped "1250.50+889.90" -appLanguage ms $N
stamp "sums over"
