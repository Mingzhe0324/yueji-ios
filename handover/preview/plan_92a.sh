# 1.92.0, first build: accounts as logos in every form, one line on the AI, quiet arrows on rows that open.
look light
clock 13
N="-festivalThemes NO"
still warm 7 -previewTab 0 $N
Z=1300
still c_entry 7 -previewScreen entrynew $N
Y=1
still c_entry_low 9 -previewScreen entrynew -previewScroll 420 $N
still c_income 7 -previewScreen income $N
still c_received 7 -previewScreen received $N
still c_loan 7 -previewScreen loan $N
still c_settlereview 7 -previewScreen settlereview $N
still c_scan 6 -previewScreen scan $N
still c_ai 6 -previewScreen ai $N
still c_settings 6 -previewScreen settings $N
still c_about 6 -previewScreen about $N
still c_backups 6 -previewScreen backups $N
still c_guide1 6 -previewScreen guidetopic -previewTopic expense -previewStep 1 $N
bash preview/publish.sh
look dark
still d_entry 7 -previewScreen entrynew -previewScroll 420 $N
still d_income 7 -previewScreen income $N
look light
size accessibility-extra-large
still f_income 7 -previewScreen income $N
size large
bash preview/publish.sh
motion testAccountRow
bash preview/publish.sh
units
bash preview/publish.sh
