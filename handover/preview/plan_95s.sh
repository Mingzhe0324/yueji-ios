# 1.95.0: the same pages with titles and large figures in New York, to compare.
N="-festivalThemes NO"
look light
clock 13
still s_warm 7 -previewTab 0 $N
still s_over 7 -previewTab 0 $N
still s_ledger 5 -previewTab 1 $N
still s_accounts 6 -previewTab 5 $N
still s_zh 6 -previewTab 0 -appLanguage zh-Hans $N
look dark
clock 21
still s_over_dark 7 -previewTab 0 $N
bash preview/publish.sh
