#!/bin/zsh -e
# Builds build/Pi Utility.app.
cd ${0:h}; swift build -c release
# The version is the newest tag, such as v0.2, and the build number counts the commits.
Version=$(git describe --tags --abbrev=0 --match "v[0-9]*" 2>/dev/null || echo v0.1); Build=$(git rev-list --count HEAD 2>/dev/null || echo 1)
App="build/Pi Utility.app"; rm -rf "$App"; mkdir -p "$App/Contents/MacOS" "$App/Contents/Resources"
cp .build/release/PiUtility "$App/Contents/MacOS/Pi Utility"
cp -R Sources/PiUtility/Languages Resources/Boards Resources/Models Resources/Board.metal Resources/devices.json Resources/BOARD-LICENSE.txt Resources/Credits.html "$App/Contents/Resources/"
xcrun actool Resources/AppIcon.icon --compile "$App/Contents/Resources" --app-icon AppIcon --platform macosx --target-device mac --minimum-deployment-target 26.0 --output-partial-info-plist .build/icon.plist >/dev/null
/usr/libexec/PlistBuddy -c "Add CFBundleIdentifier string local.pi-utility" -c "Add CFBundleExecutable string Pi Utility" -c "Add CFBundleName string Pi Utility" \
    -c "Add CFBundlePackageType string APPL" -c "Add CFBundleShortVersionString string ${Version#v}" -c "Add CFBundleVersion string $Build" \
    -c "Add CFBundleIconFile string AppIcon" -c "Add CFBundleIconName string AppIcon" \
    -c "Add NSAppleEventsUsageDescription string Pi Utility restarts your Raspberry Pi when you choose Restart." \
    -c "Add NSHighResolutionCapable bool true" -c "Add LSMinimumSystemVersion string 26.0" "$App/Contents/Info.plist" >/dev/null
codesign -s - -f "$App" 2>/dev/null
echo "$App"
