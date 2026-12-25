# The redesign, first compile: the five tabs and the pages behind them, in the light look.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still o1 16 -previewTab 0 $N
still a1 9 -previewTab 5 $N
still f1 9 -previewTab 3 $N
still l1 9 -previewTab 1 $N
still t1 9 -previewTab 6 $N
bash preview/publish.sh
still o2 9 -previewTab 0 -previewScroll 560 $N
still o3 9 -previewTab 0 -previewScroll 1150 $N
still o4 9 -previewTab 0 -previewScroll 3000 $N
still a2 9 -previewTab 5 -previewScroll 520 $N
still a3 9 -previewTab 5 -previewScroll 3000 $N
still f2 9 -previewTab 3 -previewScroll 3000 $N
still l2 9 -previewTab 1 -previewScroll 560 $N
still t2 9 -previewTab 6 -previewScroll 3000 $N
bash preview/publish.sh
for p in settings notify looks about bills savings health account friend splits claims inbox tax networth car debts warranties shopping travel trip challenges compare year review category upcoming forecast rates duplicates protect categories ai backups; do still p_$p 8 -previewScreen $p $N; done
bash preview/publish.sh
for p in settings bills health account friend claims tax networth car review year category; do still q_$p 8 -previewScreen $p -previewScroll 640 $N; done
for p in invest stock stockpage stockstart stockcompare stockcover stockchat prices guides; do still r_$p 8 -previewScreen $p -previewScope preview $N; done
for p in parking parked parkdetail; do still r_$p 10 -previewScreen $p -previewScope preview $N; done
still r_stock2 9 -previewScreen stock -previewScroll 600 -previewScope preview $N
still r_parked2 9 -previewScreen parked -previewScroll 600 -previewScope preview $N
still r_invest2 9 -previewScreen invest -previewScroll 600 -previewScope preview $N
stamp "light over"
bash preview/publish.sh
