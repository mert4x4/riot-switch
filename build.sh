#!/bin/zsh
# Builds "build/Riot Switch.app". With --install, also installs the app and the CLI.
set -euo pipefail
cd "${0:A:h}"
APP="build/Riot Switch.app"
CONFIG="${CONFIG:-release}"
swift build -c "$CONFIG"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [[ ! -f Resources/AppIcon.icns ]]; then
  set_dir=build/AppIcon.iconset; mkdir -p "$set_dir"
  swift scripts/make-icon.swift build/icon.png
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon.png --out "$set_dir/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) build/icon.png --out "$set_dir/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$set_dir" -o Resources/AppIcon.icns
fi
cp .build/$CONFIG/RiotSwitch "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns Resources/riot-switch "$APP/Contents/Resources/"
# A stable identity keeps macOS permissions across rebuilds; fall back to ad-hoc.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --sign "${ID:--}" "$APP"
print "Built $APP"
if [[ ${1:-} == --install ]]; then
  ditto "$APP" "/Applications/Riot Switch.app"
  install -m 755 Resources/riot-switch "$HOME/.local/bin/riot-switch"
  print "Installed /Applications/Riot Switch.app and ~/.local/bin/riot-switch"
fi
