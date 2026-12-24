#!/bin/zsh
# Builds Inkwell.app in this folder. Needs Apple's free Command Line Tools, not Xcode.
set -euo pipefail
cd "${0:a:h}"

if ! xcode-select -p >/dev/null 2>&1; then
  echo "Inkwell needs Apple's Command Line Tools. Install them with:"
  echo "  xcode-select --install"
  exit 1
fi

echo "Building Inkwell. The first time takes a minute or two."
swift build -c release --product Inkwell
binary="$(swift build -c release --show-bin-path)/Inkwell"

app=Inkwell.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Inkwell"
cp Support/Info.plist "$app/Contents/Info.plist"
cp Support/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

# Signed for this Mac only, which is all an app you built yourself needs.
xattr -cr "$app"
codesign --force --sign - "$app"
echo "Built $PWD/$app"
