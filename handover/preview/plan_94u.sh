# After an update: 1.92.0 (it knew no shortcuts yet) is opened and left, this version goes over it, then the icon is held.
OLD=810f903163920dad6f64275675137ba93b1855c7
( git fetch -q --depth 1 origin $OLD && git worktree add -q --detach /tmp/oldapp $OLD ) > /tmp/old.log 2>&1
( cd /tmp/oldapp && xcodebuild build -project YueJi.xcodeproj -scheme YueJi -configuration Debug -destination "platform=iOS Simulator,id=$ID" -derivedDataPath ddold ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO DEBUG_INFORMATION_FORMAT=dwarf CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO >> /tmp/old.log 2>&1 )
stamp "old build exit $?"; tail -3 /tmp/old.log >> "$OUT/status.txt"
OLDAPP=$(find /tmp/oldapp/ddold/Build/Products -maxdepth 2 -name YueJi.app | head -1)
version() { /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$1/Info.plist"; }
stamp "old $(version "$OLDAPP"), new $(version "$APP")"
look light
xcrun simctl terminate "$ID" $APPID 2>/dev/null; xcrun simctl uninstall "$ID" $APPID; xcrun simctl install "$ID" "$OLDAPP"
C=$(xcrun simctl get_app_container "$ID" $APPID data); mkdir -p "$C/Library/Preferences"
for k in completedUsageGuide automaticSystemAlertsBuild65; do defaults write "$C/Library/Preferences/$APPID" $k -bool YES; done
for k in openingAnimationEnabled automationNotifications feedbackSounds festivalThemes; do defaults write "$C/Library/Preferences/$APPID" $k -bool NO; done
xcrun simctl launch "$ID" $APPID >/dev/null; sleep 10
xcrun simctl io "$ID" screenshot "$OUT/u_old.png" >/dev/null 2>&1; jpg "$OUT/u_old.png"
xcrun simctl launch "$ID" com.apple.Preferences >/dev/null; sleep 4
xcrun simctl install "$ID" "$APP"; stamp "installed over it: $(version "$(xcrun simctl get_app_container "$ID" $APPID app)")"
xcrun simctl terminate "$ID" com.apple.Preferences; sleep 1
motion testIconAfterUpdate
cp "$(xcrun simctl get_app_container "$ID" $APPID data)/Documents/icon.txt" "$OUT/icon.txt" 2>/dev/null
bash preview/publish.sh
