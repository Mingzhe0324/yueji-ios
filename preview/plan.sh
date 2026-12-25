# 2.2.0: the jar widget after its layout fix, then on the simulator's Home Screen; the star between two cards; the reminder's answers.
look light
clock 13
N="-festivalThemes NO -previewStill YES -yearStory.offered.v1 2026+"
still x_jar2 16 -previewScreen jarwidgets2 $N
still x_jar3 9 -previewScreen jarwidgets3 $N
still x_jar2_zh 9 -previewScreen jarwidgets2 -appLanguage zh $N
still x_jar3_ms 9 -previewScreen jarwidgets3 -appLanguage ms $N
stamp "walls over"
bash preview/publish.sh
motion testJarWidget
stamp "jar placed"
bash preview/publish.sh
motion testCardStar
stamp "cards over"
bash preview/publish.sh
motion testReminder
stamp "all over"
bash preview/publish.sh
