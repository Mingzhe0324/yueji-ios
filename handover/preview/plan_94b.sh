# 1.94.0, second build: the Home Screen widget drawn in the app, its links, then the walkthrough.
N="-festivalThemes NO"
look light
clock 13
still q_warm 7 -previewTab 0 $N
still q_widgets 6 -previewScreen widgets $N
still q_widgets_zh 6 -previewScreen widgets $N -appLanguage zh-Hans
still q_widgets_ms 6 -previewScreen widgets $N -appLanguage ms
look dark
still q_dark_widgets 6 -previewScreen widgets $N
look light
bash preview/publish.sh
motion testWidgetLinks
bash preview/publish.sh
walk
bash preview/publish.sh
