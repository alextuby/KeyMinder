#!/usr/bin/env bash
# Builds a Release .app and packages it as a drag-to-Applications .dmg for a GitHub release.
# Usage: ./build.sh <version>   e.g. ./build.sh 0.3
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:?Usage: ./build.sh <version, e.g. 0.3>}"

command -v create-dmg >/dev/null || { echo "create-dmg not found - install with: brew install create-dmg" >&2; exit 1; }

# xcode-select may point at Command Line Tools only; fall back to the full Xcode.
if ! xcodebuild -version >/dev/null 2>&1; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

PROJECT="KeyMinder.xcodeproj"
SCHEME="KeyMinder"
BUILD_DIR="$(pwd)/build"
DERIVED_DATA="$BUILD_DIR/DerivedData"
APP_PATH="$DERIVED_DATA/Build/Products/Release/KeyMinder.app"
DMG_PATH="$BUILD_DIR/KeyMinder-$VERSION.dmg"

rm -rf "$BUILD_DIR"

# No Developer ID certificate is installed on this machine, so this ad-hoc
# signs (CODE_SIGN_IDENTITY=-) instead of a real distribution signature.
# ponytail: unsigned/unnotarized release, Gatekeeper will warn on first launch.
# Upgrade path: get a Developer ID Application cert + `xcrun notarytool submit`
# if that friction becomes a real problem for users.
xcodebuild build \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -derivedDataPath "$DERIVED_DATA" \
    MARKETING_VERSION="$VERSION" \
    CODE_SIGN_IDENTITY="-" \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=YES

mkdir -p "$BUILD_DIR"
create-dmg \
    --volname "KeyMinder" \
    --window-size 480 300 \
    --icon-size 100 \
    --icon "KeyMinder.app" 120 150 \
    --app-drop-link 360 150 \
    "$DMG_PATH" \
    "$APP_PATH"

echo ""
echo "Built: $DMG_PATH"
