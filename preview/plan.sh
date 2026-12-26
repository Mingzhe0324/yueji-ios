# 2.3.0's newest pages: shortcuts of your own, refunds like an entry, and the small flaws, in every look.
look light
clock 13
N="-festivalThemes NO -yearStory.offered.v1 2026+ -moon.greeted.v1 YES -skyScenes NO"
P="-previewPages YES -previewSettled YES"
still warm 20 -previewTab 0 $N
still shortcuts 9 -previewScreen shortcuts $N
still refunds 9 -previewScreen refunds -previewPages YES $N
still refunds_low 9 -previewScreen refunds -previewPages YES -previewScroll 500 $N
still refunds_done 9 -previewScreen refunds $P $N
still refunds_done_low 9 -previewScreen refunds $P -previewScroll 500 $N
still settled 9 -previewScreen settled $P $N
still statement 9 -previewScreen statement -previewPages YES $N
still stockhistory 9 -previewScreen stockhistory -previewScope preview $N
still home_mine 9 -previewTab 0 -home.shortcuts.v1 parking,income,fuel,savings $N
still notify 9 -previewScreen notify $N
still settings 9 -previewScreen settings $N
stamp "light over"
bash preview/publish.sh
motion testShortcuts
stamp "motion over"
bash preview/publish.sh
look dark
clock 21
still d_shortcuts 16 -previewScreen shortcuts $N
still d_refunds 9 -previewScreen refunds $P $N
still d_home_mine 9 -previewTab 0 -home.shortcuts.v1 parking,income,fuel,savings $N
look light
clock 13
stamp "dark over"
for l in zh ms; do
  still ${l}_shortcuts 9 -previewScreen shortcuts -appLanguage $l $N
  still ${l}_refunds 9 -previewScreen refunds $P -appLanguage $l $N
  still ${l}_parking 9 -previewScreen parking -previewPages YES -appLanguage $l $N
  still ${l}_sky 9 -previewScreen sky -appLanguage $l -festivalThemes NO
  still ${l}_settings 9 -previewScreen settings -previewScroll 500 -appLanguage $l $N
  still ${l}_home 9 -previewTab 0 -appLanguage $l -home.shortcuts.v1 parking,income,fuel,savings $N
done
stamp "words over"
bash preview/publish.sh
size accessibility-extra-large
still x_warm 14 -previewTab 0 $N
for s in shortcuts refunds parking sky statement category settings account; do still x_$s 9 -previewScreen $s $P $N; done
still x_home 9 -previewTab 0 -previewScroll 300 -home.shortcuts.v1 parking,income,fuel,savings $N
still x_accounts 9 -previewTab 5 $N
stamp "large over"
bash preview/publish.sh
