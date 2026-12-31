# Survey of 3.4.0 in the light look: every tab from top to bottom, then every page.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still tab0_1 16 -previewTab 0 $N
for t in 1 6 5 3; do still tab${t}_1 8 -previewTab $t $N; done
for y in 600 1200 1800 5000; do still tab0_$y 7 -previewTab 0 -previewScroll $y $N; done
for y in 600 5000; do for t in 1 6 5 3; do still tab${t}_$y 7 -previewTab $t -previewScroll $y $N; done; done
stamp "tabs over"
bash preview/publish.sh
for p in entrynew detail category account friend chong settle bills billpage savings goal upcoming review year compare health forecast budgetsaved; do still p_$p 7 -previewScreen $p $N; done
stamp "money over"
bash preview/publish.sh
for p in tax debts warranties claims claimpage splits fuel car networth rates challenges trips trip shopping prices priceitem chargewatch pricealerts shops inbox notice incoming incomepage; do still p_$p 7 -previewScreen $p $N; done
stamp "tools over"
bash preview/publish.sh
for p in settings looks backups about notify ai categories automation protect export duplicates screenshots scan parking parked parkdetail invest stockpage stockcompare guides path moments; do still p_$p 7 -previewScreen $p $N; done
stamp "pages over"
bash preview/publish.sh
for p in account review health tax trip settings detail category prices stockpage parkdetail networth car upcoming; do still q_$p 7 -previewScreen $p -previewScroll 640 $N; done
stamp "survey over"
