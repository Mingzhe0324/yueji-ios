# 2.2.0: the icons in layers. What the build made of them, how iOS draws them, and the real Home Screen.
look light
clock 13
{ ls -la "$APP" | grep -i icon; plutil -p "$APP/Info.plist" | grep -i -A3 icon | head -60; } > "$OUT/icons.txt" 2>&1
xcrun assetutil --info "$APP/Assets.car" > /tmp/assets.json 2>/dev/null
python3 - /tmp/assets.json >> "$OUT/icons.txt" 2>&1 <<'PY'
import json, sys
for e in json.load(open(sys.argv[1])):
    name = str(e.get('Name') or e.get('AssetName') or '')
    if 'AppIcon' in name or 'icon' in str(e.get('AssetType', '')).lower():
        print({k: e[k] for k in ('AssetType', 'Name', 'Idiom', 'Appearance', 'PixelWidth', 'RenditionName', 'SizeOnDisk', 'Deployment Target', 'MinDeploymentTarget') if k in e})
PY
X="$(dirname "$(xcode-select -p)")"; IC="$X/Applications/Icon Composer.app/Contents/Executables/ictool"
for d in YueJi/Icons/*.icon; do n=$(basename "$d" .icon)
  for r in Default Dark TintedLight TintedDark ClearLight ClearDark; do
    "$IC" "$d" --export-image --output-file "$OUT/g_${n}_$r.png" --platform iOS --rendition $r --width 512 --height 512 --scale 1 >> "$OUT/ictool_log.txt" 2>&1 || echo "$n $r exit $?" >> "$OUT/ictool_log.txt"
  done
done
stamp "icons drawn"
bash preview/publish.sh
motion testIconLooks
stamp "looks taken"
bash preview/publish.sh
motion testIcon
stamp "icons over"
