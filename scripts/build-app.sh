#!/usr/bin/env bash
# Builds a universal (Apple silicon + Intel), ad-hoc signed app bundle.
#   ./scripts/build-app.sh [--install]
#       build/Kufi Dev.app (bundle id dev.sndrnz.Kufi.dev, URL scheme kufi-dev://). It keeps
#       its own settings and channel, so it runs next to an installed Kufi.
#   ./scripts/build-app.sh --release [--install]
#       build/Kufi.app (bundle id dev.sndrnz.Kufi) and build/Kufi.zip, as published by the
#       release workflow. With --install this replaces /Applications/Kufi.app, including
#       one installed with Homebrew, and uses its settings.
#   --install copies the app to /Applications, then launches it.
#
# The version comes from $VERSION (set by the release workflow from the git tag),
# otherwise from `git describe` (e.g. "0.1.0-3-gabc1234" between releases).
set -euo pipefail
cd "$(dirname "$0")/.."

RELEASE=false
INSTALL=false
for arg in "$@"; do
    case "$arg" in
        --release) RELEASE=true ;;
        --install) INSTALL=true ;;
        *) echo "usage: $0 [--release] [--install]" >&2; exit 64 ;;
    esac
done

if $RELEASE; then
    NAME=Kufi
    EXECUTABLE=Kufi
    BUNDLE_ID=dev.sndrnz.Kufi
    URL_SCHEME=kufi
else
    NAME="Kufi Dev"
    EXECUTABLE=KufiDev
    BUNDLE_ID=dev.sndrnz.Kufi.dev
    URL_SCHEME=kufi-dev
fi
APP="build/$NAME.app"
ARCHS=(--arch arm64 --arch x86_64)

VERSION="${VERSION:-$(git describe --tags --match 'v[0-9]*' --always --dirty 2>/dev/null || echo 0.0.0-dev)}"
VERSION="${VERSION#v}"
BUILD_NUMBER=$(git rev-list --count HEAD 2>/dev/null || echo 1)

echo "==> Compiling"
swift build -c release "${ARCHS[@]}"
BIN_DIR=$(swift build -c release "${ARCHS[@]}" --show-bin-path)

echo "==> Assembling $APP"
rm -rf "$APP"
$RELEASE && rm -f build/Kufi.zip
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Kufi" "$APP/Contents/MacOS/$EXECUTABLE"
PLIST="$APP/Contents/Info.plist"
cp Resources/Info.plist "$PLIST"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$PLIST"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$PLIST"
if ! $RELEASE; then
    plutil -replace CFBundleName -string "$NAME" "$PLIST"
    plutil -replace CFBundleDisplayName -string "$NAME" "$PLIST"
    plutil -replace CFBundleExecutable -string "$EXECUTABLE" "$PLIST"
    plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$PLIST"
    plutil -replace CFBundleURLTypes.0.CFBundleURLName -string "$BUNDLE_ID" "$PLIST"
    plutil -replace CFBundleURLTypes.0.CFBundleURLSchemes -json "[\"$URL_SCHEME\"]" "$PLIST"
fi
echo "    $BUNDLE_ID, version $VERSION ($BUILD_NUMBER)"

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

if $RELEASE; then
    ditto -c -k --keepParent "$APP" build/Kufi.zip
    echo "==> Done: $APP and build/Kufi.zip"
else
    echo "==> Done: $APP"
fi

if $INSTALL; then
    # Wait for a running instance to actually exit; `open` right after `pkill` can catch
    # the dying instance and fail to launch the new one.
    if pgrep -x "$EXECUTABLE" >/dev/null; then
        pkill -x "$EXECUTABLE" 2>/dev/null || true
        for _ in {1..50}; do
            pgrep -x "$EXECUTABLE" >/dev/null || break
            sleep 0.1
        done
        pkill -9 -x "$EXECUTABLE" 2>/dev/null || true
    fi
    rm -rf "/Applications/$NAME.app"
    cp -R "$APP" /Applications/
    open "/Applications/$NAME.app"
    echo "==> Installed to /Applications/$NAME.app and launched"
fi
