# The redesign, final code: the last fixes, every page changed since the first compile, then other languages, dark, large text and the small iPhone.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still o1 16 -previewTab 0 $N
still a_accounts 9 -previewTab 5 $N
for p in parking parked parkdetail invest stockpage stockchat; do still a_$p 9 -previewScreen $p -previewScope preview $N; done
for p in parked health networth year category car; do still b_$p 8 -previewScreen $p -previewScope preview -previewScroll 640 $N; done
stamp "fixes over"
bash preview/publish.sh
for p in billpage claimpage incomepage taxsum pricescan priceitem budgetsaved export months scan about claims tax goal fuel debts challenges bills; do still c_$p 8 -previewScreen $p $N; done
still c_scanned 9 -previewScreen scanned $N
still t1 9 -previewTab 6 $N
stamp "pages over"
bash preview/publish.sh
for p in 0 1 2 3 4; do still g_$p 9 -previewScreen guidewall -previewStep $p $N; done
for p in scanned about pricescan billpage claimpage incomepage taxsum priceitem tax parking parkdetail stockpage; do still d_$p 8 -previewScreen $p -previewScope preview -previewScroll 640 $N; done
for p in invest stock stockstart stockcompare stockcover prices guides; do still d_$p 9 -previewScreen $p -previewScope preview $N; done
stamp "light over"
bash preview/publish.sh
look dark
clock 21
for t in 0 1 6 5 3; do still n_tab$t 9 -previewTab $t $N; done
for p in parked parking scan billpage claimpage tax settings bills account friend savings review networth taxsum invest stockpage; do still n_$p 8 -previewScreen $p -previewScope preview $N; done
stamp "dark over"
bash preview/publish.sh
look light
clock 13
Z="-appLanguage zh"; M="-appLanguage ms"
for p in settings notify looks bills account friend claims tax category parked health backups; do still z_$p 8 -previewScreen $p -previewScope preview $N $Z; done
for p in settings notify looks bills account friend claims tax category parked health backups; do still y_$p 8 -previewScreen $p -previewScope preview $N $M; done
stamp "languages over"
bash preview/publish.sh
size accessibility-extra-large
for t in 0 1 6 5 3; do still x_tab$t 9 -previewTab $t $N; done
for p in parked parking scan billpage claimpage settings bills account friend; do still x_$p 8 -previewScreen $p -previewScope preview $N; done
size large
stamp "large over"
bash preview/publish.sh
phone "iPhone SE (3rd generation)"
still s_warm 20 -previewTab 0 $N
for t in 0 5; do still s_tab$t 9 -previewTab $t $N; done
for p in settings bills account friend tax category parked parking savings scan year; do still s_$p 8 -previewScreen $p -previewScope preview $N; done
stamp "small over"
bash preview/publish.sh
