# 2.2.0, first look: a star between two bank cards, the months' moons, the moon's reminder; then their pages in other looks.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
S="$N -screenshotSample NO -previewSeed YES"
still n_on 16 -previewScreen notify -dailyReminder YES -previewRun 6 $S
bash preview/publish.sh
motion testCardStar
bash preview/publish.sh
motion testMoonShelf
bash preview/publish.sh
motion testReminder
stamp "films over"
bash preview/publish.sh
still n_off 9 -previewScreen notify -previewRun 6 $S
still n_zh 9 -previewScreen notify -dailyReminder YES -previewRun 29 -appLanguage zh $S
still n_ms 9 -previewScreen notify -dailyReminder YES -previewRun 0 -appLanguage ms $S
still n_calm 9 -previewScreen notify -dailyReminder YES -previewRun 3 -dailyStar NO $S
still m_low 9 -previewScreen moments -previewRun 88 $N
still m_tall 10 -previewScreen moments -previewRun 88 -previewTall YES $N
still m_tall_zh 10 -previewScreen moments -previewRun 400 -previewTall YES -appLanguage zh $N
still m_tall_ms 10 -previewScreen moments -previewRun 12 -previewTall YES -appLanguage ms $N
still w_new 9 -previewScreen about $N
still w_new_zh 9 -previewScreen about -appLanguage zh $N
bash preview/publish.sh
look dark
clock 21
still n_dark 9 -previewScreen notify -dailyReminder YES -previewRun 6 $S
still m_dark 10 -previewScreen moments -previewRun 88 -previewTall YES $N
look light
clock 13
size accessibility-extra-large
still n_big 9 -previewScreen notify -dailyReminder YES -previewRun 6 $S
still m_big 10 -previewScreen moments -previewRun 88 -previewTall YES $N
size large
phone "iPhone SE (3rd generation)"
still n_se 16 -previewScreen notify -dailyReminder YES -previewRun 6 $S
still m_se 9 -previewScreen moments -previewRun 88 $N
still m_se_tall 10 -previewScreen moments -previewRun 88 -previewTall YES $N
stamp "first look over"
bash preview/publish.sh
