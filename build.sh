#!/bin/zsh
# Builds "build/Riot Switch.app". With --install, also installs the app and the CLI.
set -euo pipefail
cd "${0:A:h}"
APP="build/Riot Switch.app"
CONFIG="${CONFIG:-release}"
swift build -c "$CONFIG"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Compiles the Icon Composer file into Assets.car (light, dark, tinted) plus a fallback .icns.
xcrun actool Resources/AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon \
  --platform macosx --minimum-deployment-target 26.0 \
  --output-partial-info-plist build/icon-info.plist >/dev/null
cp .build/$CONFIG/RiotSwitch "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/riot-switch "$APP/Contents/Resources/"
# A stable identity keeps macOS permissions across rebuilds; fall back to ad-hoc.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --sign "${ID:--}" "$APP"
print "Built $APP"
if [[ ${1:-} == --install ]]; then
  ditto "$APP" "/Applications/Riot Switch.app"
  install -m 755 Resources/riot-switch "$HOME/.local/bin/riot-switch"
  print "Installed /Applications/Riot Switch.app and ~/.local/bin/riot-switch"
fi
