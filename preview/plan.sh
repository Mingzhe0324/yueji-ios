# The first opening of a day in a real ledger: what the sky has today comes out from behind the moon by itself, on a festival and on an ordinary day.
look light
clock 13
R="-screenshotSample NO -previewSeed YES -previewRun 12 -previewJars YES -moon.greeted.v1 YES -yearStory.offered.v1 2026+"
still seeded 25 -previewTab 0 -festivalThemes NO $R
film greet_plain 15 3 -previewTab 0 -sky.greeted.v1 0 -festivalThemes NO $R
film greet_cny 15 3 -previewTab 0 -sky.greeted.v1 0 -festivalThemes YES -festivalPreview chineseNewYear $R
film greet_merdeka 15 3 -previewTab 0 -sky.greeted.v1 0 -festivalThemes YES -festivalPreview merdeka $R
film greet_opening 17 3 -previewTab 0 -sky.greeted.v1 0 -festivalThemes YES -festivalPreview christmas $R -openingAnimationEnabled YES
stamp "greetings over"
bash preview/publish.sh
