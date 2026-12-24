# 1.88.0: challenges, empty states, bills in RM, refund, year of an empty ledger, notices, then units.
look light
clock 13
N="-festivalThemes NO"
for s in challenges bills refund netsettle incoming noticeincome inbox; do still a_$s 5 -previewScreen $s $N; done
still a_challenges_low 6 -previewScreen challenges -previewScroll 500 $N
still a_tools 5 -previewTab 6 $N -appLanguage ms
E="-screenshotSample NO"
for s in challenges claims year forecast review inbox; do still c_$s 5 -previewScreen $s $N $E; done
for t in 1 5; do still c_tab$t 5 -previewTab $t $N $E; done
look dark
still d_challenges 5 -previewScreen challenges $N
still d_forecast 5 -previewScreen forecast $N $E
look light
size accessibility-extra-large
still e_challenges 5 -previewScreen challenges $N
still e_challenges_low 6 -previewScreen challenges -previewScroll 900 $N
still e_claims 5 -previewScreen claims $N $E
still e_refund 5 -previewScreen refund $N
size large
bash preview/publish.sh
units
