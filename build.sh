#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="build/SEU Calendar.app"
bin="$app/Contents/MacOS/SEUCalendar"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Sources/Info.plist "$app/Contents/"
cp Sources/*.js "$app/Contents/Resources/"
for arch in "${@:-$(uname -m)}"; do
  xcrun swiftc -module-cache-path build/cache -target "$arch-apple-macos14.0" Sources/*.swift -o "build/$arch"
done
inputs=()
for arch in "${@:-$(uname -m)}"; do inputs+=("build/$arch"); done
xcrun lipo -create "${inputs[@]}" -output "$bin"
codesign --force --sign - "$app"
