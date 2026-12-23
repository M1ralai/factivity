#!/bin/bash
# build/Akvaryum.app üretir. "--run" verilirse açar, "--universal" ile Apple silicon + Intel derler.
set -euo pipefail
cd "$(dirname "$0")/.."
flags=(-c release)
run=
for a in "$@"; do
  case "$a" in
    --run) run=1 ;;
    --universal) flags+=(--arch arm64 --arch x86_64) ;;
    *) echo "Bilinmeyen seçenek: $a" >&2; exit 2 ;;
  esac
done
swift build "${flags[@]}" --product Akvaryum
app=build/Akvaryum.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build "${flags[@]}" --show-bin-path)/Akvaryum" "$app/Contents/MacOS/"
strip -Sx "$app/Contents/MacOS/Akvaryum" 2>/dev/null  # derleme yolları pakete girmesin
rsync -a --delete Art/ "$app/Contents/Resources/Art/"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Akvaryum</string>
<key>CFBundleIdentifier</key><string>local.akvaryum</string>
<key>CFBundleName</key><string>Akvaryum</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$app" 2>/dev/null
echo "Hazır: $app"
if [ -n "$run" ]; then open "$app"; fi
