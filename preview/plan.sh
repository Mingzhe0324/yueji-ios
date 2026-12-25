# 1.99.0: the pages the moon came to last, other languages, a small phone's text, then the night.
look light
clock 13
N="-festivalThemes NO -previewStill YES"
still w_welcome 5 -previewScreen welcome $N
still w_create 5 -previewScreen welcome -previewMode YES $N
still w_login 5 -previewScreen welcome -previewMode NO $N
still w_cheer 4 -previewScreen cheer $N
still w_story0 5 -previewScreen story -previewStep 0 $N
still w_story9 5 -previewScreen story -previewStep 99 $N
still w_goal 5 -previewScreen goal $N
still w_goals 5 -previewScreen savings $N
still w_looks 6 -previewScreen looks $N
still w_about 5 -previewScreen about $N
bash preview/publish.sh
still z_question 9 -previewSeed YES -previewRun 12 -appLanguage zh $N
still z_path 8 -previewScreen path -appLanguage zh $N
still z_card 4 -previewScreen daycard -previewRun 12 -appLanguage zh $N
still z_hundred 6 -previewScreen milestone -previewDays 100 -appLanguage zh $N
still z_welcome 5 -previewScreen welcome -appLanguage zh $N
still y_question 9 -previewSeed YES -previewRun 12 -appLanguage ms $N
still y_path 8 -previewScreen path -appLanguage ms $N
still y_card 4 -previewScreen daycard -previewRun 12 -appLanguage ms $N
bash preview/publish.sh
size accessibility-large
still l_question 9 -previewSeed YES -previewRun 12 $N
still l_path 8 -previewScreen path $N
still l_card 4 -previewScreen daycard -previewRun 12 $N
still l_welcome 5 -previewScreen welcome $N
still l_goal 5 -previewScreen goal $N
size large
bash preview/publish.sh
look dark
clock 21
still d_welcome 5 -previewScreen welcome $N
still d_cheer 4 -previewScreen cheer $N
still d_story0 5 -previewScreen story -previewStep 0 $N
still d_goal 5 -previewScreen goal $N
still d_overview 7 -previewTab 0 $N
bash preview/publish.sh
film f_welcome 5 10 -previewScreen welcome -festivalThemes NO
film f_cheer 5 10 -previewScreen cheer -festivalThemes NO
bash preview/publish.sh
