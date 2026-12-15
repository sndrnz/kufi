#!/usr/bin/env bash
# Builds build/Kufi.app (universal: Apple silicon + Intel) and build/Kufi.zip.
#   ./scripts/build-app.sh            build only
#   ./scripts/build-app.sh --install  build and copy to /Applications, then launch
#
# The version comes from $VERSION (set by the release workflow from the git tag),
# otherwise from `git describe` (e.g. "0.1.0-3-gabc1234" between releases).
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/Kufi.app
ARCHS=(--arch arm64 --arch x86_64)

VERSION="${VERSION:-$(git describe --tags --match 'v[0-9]*' --always --dirty 2>/dev/null || echo 0.0.0-dev)}"
VERSION="${VERSION#v}"
BUILD_NUMBER=$(git rev-list --count HEAD 2>/dev/null || echo 1)

echo "==> Compiling"
swift build -c release "${ARCHS[@]}"
BIN_DIR=$(swift build -c release "${ARCHS[@]}" --show-bin-path)

echo "==> Assembling $APP"
rm -rf "$APP" build/Kufi.zip
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Kufi" "$APP/Contents/MacOS/Kufi"
cp Resources/Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP/Contents/Info.plist"
echo "    version $VERSION ($BUILD_NUMBER)"

echo "==> Compiling icon"
# actool (full Xcode) turns the Icon Composer file into Assets.car + Kufi.icns.
# With only the command line tools installed, fall back to the prebuilt .icns.
if xcrun --find actool >/dev/null 2>&1 && xcrun actool "$PWD/assets/Kufi.icon" \
    --compile "$PWD/$APP/Contents/Resources" --app-icon Kufi --platform macosx \
    --minimum-deployment-target 26.0 \
    --output-partial-info-plist "$PWD/build/icon-partial.plist" >/dev/null; then
    rm -f build/icon-partial.plist
else
    echo "    actool unavailable, using assets/Kufi.icns"
    cp assets/Kufi.icns "$APP/Contents/Resources/Kufi.icns"
fi

echo "==> Signing (ad-hoc)"
codesign --force --sign - --timestamp=none "$APP"

ditto -c -k --keepParent "$APP" build/Kufi.zip
echo "==> Done: $APP and build/Kufi.zip"

if [[ "${1:-}" == "--install" ]]; then
    pkill -x Kufi 2>/dev/null || true
    rm -rf /Applications/Kufi.app
    cp -R "$APP" /Applications/
    open /Applications/Kufi.app
    echo "==> Installed to /Applications and launched"
fi
