# 1.99.0: does it build, and how it looks.
look light
clock 13
N="-festivalThemes NO -previewStill YES"
still s_moods 5 -previewScreen moods $N
still s_sizes 5 -previewScreen moodsizes $N
still s_stars 5 -previewScreen stars $N
still s_overview 7 -previewTab 0 $N
bash preview/publish.sh
still s_question 9 -previewSeed YES -previewRun 12 $N
still s_bubble 9 -previewSeed YES -previewRun 12 -previewAction bubble $N
still s_card 4 -previewScreen daycard -previewRun 12 $N
still s_card3 4 -previewScreen daycard -previewRun 3 $N
still s_path 8 -previewScreen path $N
still s_moments 6 -previewScreen moments -previewRun 52 $N
still s_seven 6 -previewScreen milestone -previewDays 7 $N
still s_thirty 6 -previewScreen milestone -previewDays 30 $N
still s_fifty 6 -previewScreen milestone -previewDays 50 $N
still s_hundred 6 -previewScreen milestone -previewDays 100 $N
still s_reading 5 -previewScreen reading $N
still s_empty 5 -previewScreen empty $N
bash preview/publish.sh
look dark
clock 21
still n_moods 5 -previewScreen moods $N
still n_stars 5 -previewScreen stars $N
still n_question 9 -previewSeed YES -previewRun 12 $N
still n_card 4 -previewScreen daycard -previewRun 12 $N
still n_path 8 -previewScreen path $N
still n_moments 6 -previewScreen moments -previewRun 12 $N
bash preview/publish.sh
look light
clock 13
motion testStars
bash preview/publish.sh
