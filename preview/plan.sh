# 2.1.0: the icons in layers in the version that ships. What the build made of them, the icons for older iOS, the choice in Settings.
look light
clock 13
{ ls -la "$APP" | grep -i icon; plutil -p "$APP/Info.plist" | grep -i -A3 icon | head -60; } > "$OUT/icons.txt" 2>&1
cp "$APP/AppIcon60x60@2x.png" "$OUT/old_phone.png"; cp "$APP/AppIcon76x76@2x~ipad.png" "$OUT/old_pad.png"
for f in "$OUT"/old_*.png; do xcrun pngcrush -q -revert-iphone-optimizations "$f" "${f%.png}_plain.png" >/dev/null 2>&1 || sips -s format png "$f" --out "${f%.png}_plain.png" >/dev/null 2>&1; done
stamp "icons listed"
motion testIcon
stamp "icons over"
bash preview/publish.sh
units
