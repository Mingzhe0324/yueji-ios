# The first day: every tab, tool and list with nothing written down yet; then with one account and one entry; then in the dark
# and in Chinese and Malay. Last the star from one bank card to another, filmed once more.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES -openingAnimationEnabled NO"
B="-previewScope preview -previewBare YES $N"
F="-previewScope preview -previewBare first $N"
still warm 20 -previewTab 0 $N
for t in 0 1 6 5 3; do still a_tab$t 6 -previewTab $t $B; done
still a_tab0_b 6 -previewTab 0 -previewScroll 520 $B
for s in savings challenges debts health networth forecast invest tax warranties claims travel prices shopping car fuel review year upcoming compare duplicates bills parking automation; do still a_$s 6 -previewScreen $s $B; done
stamp "first day one over"
bash preview/publish.sh
for s in inbox filtered credits autostatus splits refunds screenshots scan statement export backups backup path moments stars rates months recent categories notify x_shops x_chargewatch x_hiddensubs x_friendsum x_earlier x_topups x_pricechecks x_pricealerts x_ignored x_claimpick x_planpick x_tripmap stockhistory stockcompare stockcover x_friendstatement x_batch transfer split settle entrynew income; do still b_$s 6 -previewScreen $s $B; done
stamp "first day two over"
bash preview/publish.sh
for t in 0 1 6 5 3; do still c_tab$t 6 -previewTab $t $F; done
still c_tab0_b 6 -previewTab 0 -previewScroll 520 $F
for s in account health forecast review year compare savings networth prices car upcoming months kinds; do still c_$s 6 -previewScreen $s $F; done
look dark
for t in 0 1 6 5 3; do still d_tab$t 6 -previewTab $t $B; done
for s in savings health networth forecast tax claims travel prices car parking inbox; do still d_$s 6 -previewScreen $s $B; done
look light
for l in zh ms; do for t in 0 1 5 3; do still ${l}_tab$t 6 -previewTab $t -appLanguage $l $B; done; for s in savings health networth forecast claims travel parking; do still ${l}_$s 6 -previewScreen $s -appLanguage $l $B; done; done
stamp "first entry over"
bash preview/publish.sh
motion testCardStar
stamp "between cards over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still s_warm 25 -previewTab 0 $N
for t in 0 1 6 5 3; do still s_tab$t 7 -previewTab $t $B; done
G="-previewPages YES -previewScope preview $N"
for s in fuelcalc networthitem vehiclenew correct category items photo; do still s_$s 8 -previewScreen x_$s $G; done
stamp "first day small over"
bash preview/publish.sh
