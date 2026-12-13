#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="GAN Cube Studio"
BUNDLE_DIR="$ROOT_DIR/build/${APP_NAME}.app"
CONFIG="${1:-release}"

echo "Building GANCubeStudio ($CONFIG)..."
cd "$ROOT_DIR"
swift build -c "$CONFIG"

BIN_PATH="$(swift build -c "$CONFIG" --show-bin-path)/GANCubeStudio"

rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR/Contents/MacOS"
mkdir -p "$BUNDLE_DIR/Contents/Resources"

cp "$BIN_PATH" "$BUNDLE_DIR/Contents/MacOS/GANCubeStudio"
cp "$ROOT_DIR/Resources/Info.plist" "$BUNDLE_DIR/Contents/Info.plist"

echo "Signing app bundle (ad-hoc)..."
codesign --force --deep --sign - "$BUNDLE_DIR"

echo ""
echo "Built macOS app bundle successfully:"
echo "  $BUNDLE_DIR"
echo ""
echo "Launch with:"
echo "  open \"$BUNDLE_DIR\""
