# 1.98.0: one picture of every page the before-and-after page shows, in the colours that are back, then the night.
N="-festivalThemes NO"
look light
clock 13
still p_warm 8 -previewTab 0 $N
still p_overview 7 -previewTab 0 $N
still p_ledger 6 -previewTab 1 $N
still p_accounts 7 -previewTab 5 $N
still p_friends 6 -previewTab 3 $N
for s in editor income account friend car review challenges compare goalnew trips trip about looks; do still p_$s 6 -previewScreen $s $N; done
still p_xmas 7 -previewTab 0
bash preview/publish.sh
look dark
clock 21
still q_warm 8 -previewTab 0 $N
still q_overview 7 -previewTab 0 $N
still q_ledger 6 -previewTab 1 $N
still q_accounts 7 -previewTab 5 $N
still q_looks 6 -previewScreen looks $N
bash preview/publish.sh
