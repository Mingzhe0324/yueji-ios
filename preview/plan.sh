# Every corner, light, part 2: entries, forms, sheets, settings, the guide and the moon's own pages.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+ -moon.greeted.v1 YES"
G="-previewPages YES $N"
still warm 20 -previewTab 0 $N
for s in detail detail2 incomepage billpage billsask claimpage claimlist bills recent filtered credits refunds refund returnmoney duplicates screenshots scan scanned pricescan inbox tngsetup autostatus automation settled; do still $s 7 -previewScreen $s $G; done
for s in detail billpage claimpage bills scanned; do still ${s}_b 7 -previewScreen $s -previewScroll 640 $G; done
stamp "entries over"
bash preview/publish.sh
for s in editor income transfer transferedit loan addaccount editaccount billnew goalnew tripnew tripedit trippick split settleentry received receivedincome kinds paysplit; do still $s 8 -previewScreen $s $G; done
for s in editor billnew split income loan; do still ${s}_b 8 -previewScreen $s -previewScroll 640 $G; done
stamp "forms over"
bash preview/publish.sh
for s in settings notify looks about sky shortcuts categories protect backups backup backupdetails recovery ai welcome empty; do still $s 7 -previewScreen $s -previewCloud in $G; done
for s in settings notify looks sky backups ai protect; do still ${s}_b 7 -previewScreen $s -previewScroll 640 -previewCloud in $G; done
still settings_c 7 -previewScreen settings -previewScroll 1400 -previewCloud in $G
for s in in failed conflict out; do still cloud_$s 7 -previewScreen cloud -previewCloud $s $N; done
still cloud_password 7 -previewScreen cloudpassword -previewCloud in $N
still cloud_register 7 -previewScreen cloudregister -previewCloud out $N
stamp "settings over"
bash preview/publish.sh
for s in guide guides guidetopic path moments milestone daycard cheer widgets moonwidgets jarwidgets; do still $s 9 -previewScreen $s $N; done
for p in 0 1 2 3 4; do still guidewall_$p 8 -previewScreen guidewall -previewStep $p $N; done
stamp "moon over"
bash preview/publish.sh
