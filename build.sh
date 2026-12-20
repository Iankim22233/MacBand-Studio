#!/bin/bash
# Builds "MacBand Studio.app" (release) next to this script.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/MacBandStudio"
APP="MacBand Studio.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MacBandStudio"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
echo -n "APPL????" > "$APP/Contents/PkgInfo"
# Intel build of the VST3 host: plugins with no Apple-silicon code run in it through Rosetta.
if Scripts/build-rosetta-wrapper.sh "$APP/Contents/Resources/Rosetta" > /dev/null 2>&1; then
  codesign --force --sign - "$APP/Contents/Resources/Rosetta/"* > /dev/null 2>&1 || true
else
  echo "warning: couldn't build the Rosetta host (needs Xcode's command-line tools); Intel-only VST3 plugins won't load" >&2
fi
# Ad-hoc signature, no hardened runtime: lets MacBand Studio load plugins from any developer.
codesign --force --deep --sign - "$APP"
echo "Built $(pwd)/$APP"
