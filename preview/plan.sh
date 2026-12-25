labonly
X="$(dirname "$(xcode-select -p)")"; IC="$X/Applications/Icon Composer.app/Contents/Executables/ictool"
[ -x "$IC" ] || IC="$(find "$X" -name ictool -type f 2>/dev/null | head -1)"
stamp "tool $IC"
"$IC" --help > "$OUT/ictool.txt" 2>&1; "$IC" --version >> "$OUT/ictool.txt" 2>&1
for d in preview/glass/*.icon; do n=$(basename "$d" .icon)
  for r in Default Dark TintedLight TintedDark ClearLight ClearDark; do
    "$IC" "$d" --export-image --output-file "$OUT/g_${n}_$r.png" --platform iOS --rendition $r --width 512 --height 512 --scale 1 >> "$OUT/ictool_log.txt" 2>&1 || echo "$n $r exit $?" >> "$OUT/ictool_log.txt"
  done
done
stamp "drawn"
mkdir -p /tmp/ac; cp -R preview/glass/A.icon /tmp/ac/AppIcon.icon; mkdir -p /tmp/ac/out
xcrun actool /tmp/ac/AppIcon.icon --compile /tmp/ac/out --app-icon AppIcon --enable-on-demand-resources NO --development-region en --target-device iphone --minimum-deployment-target 17.0 --platform iphoneos --output-partial-info-plist /tmp/ac/out/p.plist > "$OUT/actool.txt" 2>&1
{ ls -la /tmp/ac/out; plutil -p /tmp/ac/out/p.plist; } >> "$OUT/actool.txt" 2>&1
stamp "glass over"
bash preview/publish.sh
