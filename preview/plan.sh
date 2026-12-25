# 2.1.0: the new icon: how it is built in, the Home Screen by day and night, a notification, the choice in Settings, About.
look light
clock 13
N="-festivalThemes NO -previewStill YES"
plutil -extract CFBundleIcons json -o - "$APP/Info.plist" >> "$OUT/status.txt"; echo >> "$OUT/status.txt"
xcrun assetutil --info "$APP/Assets.car" | grep '"Name" : "AppIcon' | sort | uniq -c >> "$OUT/status.txt"
ls "$APP" | grep -i icon | tr '\n' ' ' >> "$OUT/status.txt"; du -sk "$APP/Assets.car" >> "$OUT/status.txt"
motion testIcon
bash preview/publish.sh
still i_looks 14 -previewScreen looks $N
still i_about 9 -previewScreen about $N
still i_looks_zh 9 -previewScreen looks -appLanguage zh $N
still i_none 9 -previewScreen savings -screenshotSample NO -previewSeed YES $N
bash preview/publish.sh
look dark
still i_looks_dark 9 -previewScreen looks $N
still i_none_dark 9 -previewScreen savings -screenshotSample NO -previewSeed YES -appLanguage ms $N
look light
size accessibility-extra-large
still i_looks_big 9 -previewScreen looks $N
still i_none_big 9 -previewScreen savings -screenshotSample NO -previewSeed YES $N
size large
phone "iPhone SE (3rd generation)"
still i_se 16 -previewScreen looks $N
bash preview/publish.sh
