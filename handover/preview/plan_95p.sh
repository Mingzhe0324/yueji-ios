# 1.95.0, final files: one picture of every page the before-and-after page shows, then night, languages, large text.
N="-festivalThemes NO"
look light
clock 13
still p_warm 8 -previewTab 0 $N
still p_overview 7 -previewTab 0 $N
still p_ledger 6 -previewTab 1 $N
still p_accounts 7 -previewTab 5 -previewTiltX 0.3 $N
still p_friends 6 -previewTab 3 $N
still p_tools 6 -previewTab 6 $N
bash preview/publish.sh
for s in editor income account friend car review challenges compare goalnew trips trip category year savings settings about; do still p_$s 6 -previewScreen $s $N; done
bash preview/publish.sh
still p_appdark 7 -previewTab 0 -appAppearance dark $N
still p_xmas 7 -previewTab 0
still p_zh 7 -previewTab 0 -appLanguage zh-Hans $N
still p_ms 7 -previewTab 5 -appLanguage ms $N
size accessibility-extra-large
still p_big_over 7 -previewTab 0 $N
still p_big_accounts 7 -previewTab 5 $N
size large
bash preview/publish.sh
look dark
clock 21
still q_warm 8 -previewTab 0 $N
still q_overview 7 -previewTab 0 $N
still q_ledger 6 -previewTab 1 $N
still q_account 9 -previewScreen account -previewTiltX -0.6 -previewTiltY -0.3 $N
still q_accounts 7 -previewTab 5 $N
still q_applight 7 -previewTab 0 -appAppearance light $N
still q_editor 6 -previewScreen editor $N
still q_friend 6 -previewScreen friend $N
still q_trip 6 -previewScreen trip $N
bash preview/publish.sh
