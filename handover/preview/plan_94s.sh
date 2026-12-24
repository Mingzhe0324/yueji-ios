# Every page in dark and Chinese: the walkthrough only shows light and English.
N="-festivalThemes NO -appLanguage zh-Hans"
clock 13
look dark
still d_warm 7 -previewTab 0 $N
for t in 0 1 6 5 3; do still d_a_tab$t 5 -previewTab $t $N; done
for s in editor category year savings health detail settings review fuel upcoming compare debts warranties claims bills forecast; do still d_a_$s 5 -previewScreen $s $N; done
bash preview/publish.sh
for s in tax friend chong settle friendspending refund splits repay detail2 loan scan networth car ai notify categories income account backup protect recovery; do still d_b_$s 5 -previewScreen $s $N; done
bash preview/publish.sh
for s in challenges inbox incoming incomingrepay notice noticeincome noticerefund noticetwice noticeloan rates recorded allocate netsettle addaccount split shopping transfer transferentry travel guide guidetopic about screenshots automation; do still d_c_$s 5 -previewScreen $s $N; done
bash preview/publish.sh
