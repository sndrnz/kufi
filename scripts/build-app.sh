#!/usr/bin/env bash
# Builds a universal (Apple silicon + Intel), ad-hoc signed app bundle.
#   ./scripts/build-app.sh [--install]
#       build/Kufi Dev.app (bundle id dev.sndrnz.Kufi.dev, URL scheme kufi-dev://). It keeps
#       its own settings and channel, so it runs next to an installed Kufi, and its own
#       (blueprint) icon to tell them apart.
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
    ICON=Kufi
else
    NAME="Kufi Dev"
    EXECUTABLE=KufiDev
    BUNDLE_ID=dev.sndrnz.Kufi.dev
    URL_SCHEME=kufi-dev
    ICON=KufiDev
fi
APP="build/$NAME.app"
SWIFT_FLAGS=(-c release --arch arm64 --arch x86_64)
# Turns on what only Kufi Dev has, such as the dummy buddies.
$RELEASE || SWIFT_FLAGS+=(-Xswiftc -DKUFI_DEV)

VERSION="${VERSION:-$(git describe --tags --match 'v[0-9]*' --always --dirty 2>/dev/null || echo 0.0.0-dev)}"
VERSION="${VERSION#v}"
BUILD_NUMBER=$(git rev-list --count HEAD 2>/dev/null || echo 1)

echo "==> Compiling"
swift build "${SWIFT_FLAGS[@]}"
BIN_DIR=$(swift build "${SWIFT_FLAGS[@]}" --show-bin-path)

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
    plutil -replace CFBundleIconFile -string "$ICON" "$PLIST"
    plutil -replace CFBundleIconName -string "$ICON" "$PLIST"
    plutil -replace CFBundleURLTypes.0.CFBundleURLName -string "$BUNDLE_ID" "$PLIST"
    plutil -replace CFBundleURLTypes.0.CFBundleURLSchemes -json "[\"$URL_SCHEME\"]" "$PLIST"
fi
echo "    $BUNDLE_ID, version $VERSION ($BUILD_NUMBER)"
# Settings → What's New reads the release notes from here.
cp CHANGELOG.md "$APP/Contents/Resources/CHANGELOG.md"

echo "==> Compiling icon and accent color"
# actool (full Xcode) turns the Icon Composer file into Assets.car + $ICON.icns. Only
# Assets.car has the dark and tinted variants; the .icns is the static light icon.
# Assets.car also holds the coffee AccentColor (NSAccentColorName in Info.plist), which
# macOS uses for selected settings tabs, focus rings and the like.
# $ICON_DEVELOPER_DIR picks the Xcode for actool alone (actool 26.4 to 26.6 crashes on
# Kufi.icon, see the release workflow). Without a working actool, fall back to the
# prebuilt .icns, except on CI, where a release must never silently lose its icon.
ICON_LOG=build/actool.log
ICON_ENV=()
[[ -n "${ICON_DEVELOPER_DIR:-}" ]] && ICON_ENV=(DEVELOPER_DIR="$ICON_DEVELOPER_DIR")
if env ${ICON_ENV[@]+"${ICON_ENV[@]}"} xcrun --find actool >/dev/null 2>&1 \
    && env ${ICON_ENV[@]+"${ICON_ENV[@]}"} xcrun actool "$PWD/assets/$ICON.icon" \
        "$PWD/Resources/Assets.xcassets" --accent-color AccentColor \
        --compile "$PWD/$APP/Contents/Resources" --app-icon "$ICON" --platform macosx \
        --minimum-deployment-target 26.0 \
        --output-partial-info-plist "$PWD/build/icon-partial.plist" \
        --output-format human-readable-text >"$ICON_LOG" 2>&1 \
    && [[ -f "$APP/Contents/Resources/Assets.car" ]]; then
    rm -f build/icon-partial.plist "$ICON_LOG"
else
    [[ -f "$ICON_LOG" ]] && sed 's/^/    /' "$ICON_LOG" | head -20
    if [[ -n "${CI:-}" ]]; then
        echo "error: could not compile assets/$ICON.icon" >&2
        exit 1
    fi
    echo "    actool failed or unavailable, using the static assets/$ICON.icns (no dark or tinted icon, system accent color)"
    cp "assets/$ICON.icns" "$APP/Contents/Resources/$ICON.icns"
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
