#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$ROOT_DIR/build/GANCubeStudio.swiftpm"

# Preserve existing Package.swift (contains Xcode Signing teamIdentifier / bundleIdentifier)
SAVED_PKG=""
if [[ -f "$OUT_DIR/Package.swift" ]]; then
    SAVED_PKG="$(cat "$OUT_DIR/Package.swift")"
fi

rm -rf "$OUT_DIR/Sources"
mkdir -p "$OUT_DIR/Sources"

# Copy shared cross-platform sources (Bluetooth, Cube, Models, Views) and App entry point
cp -R "$ROOT_DIR/Sources/GANCubeStudio/Bluetooth" "$OUT_DIR/Sources/"
cp -R "$ROOT_DIR/Sources/GANCubeStudio/Cube" "$OUT_DIR/Sources/"
cp -R "$ROOT_DIR/Sources/GANCubeStudio/Models" "$OUT_DIR/Sources/"
cp -R "$ROOT_DIR/Sources/GANCubeStudio/Views" "$OUT_DIR/Sources/"
cp "$ROOT_DIR/Sources/GANCubeStudioApp/GANCubeStudioApp.swift" "$OUT_DIR/Sources/GANCubeStudioApp.swift"

if [[ -n "$SAVED_PKG" ]]; then
    printf "%s" "$SAVED_PKG" > "$OUT_DIR/Package.swift"
else
cat <<'EOF' > "$OUT_DIR/Package.swift"
// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "GAN Cube Studio",
    defaultLocalization: "ja",
    platforms: [
        .iOS("17.0")
    ],
    products: [
        .iOSApplication(
            name: "GAN Cube Studio",
            targets: ["AppModule"],
            bundleIdentifier: "com.local.GANCubeStudio",
            displayVersion: "1.0.0",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .box),
            accentColor: .presetColor(.blue),
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ],
            capabilities: [
                .bluetoothAlways(purposeString: "GAN i4 Maglev などのGANスマートキューブとBluetooth接続し、回転・ジャイロ・バッテリー状態を取得するために使用します。")
            ]
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: "Sources"
        )
    ]
)
EOF
fi

echo ""
echo "Generated iPad/iOS Swift Playgrounds & Xcode App Package:"
echo "  $OUT_DIR"
echo ""
echo "Option 1 (Xcode 不要・iPad単体):"
echo "  AirDrop または iCloud Drive で build/GANCubeStudio.swiftpm を iPad に送り、"
echo "  iPad の「Swift Playgrounds」アプリで開いて実行してください。"
echo ""
echo "Option 2 (Xcode で iPad 実機インストール):"
echo "  Xcode で build/GANCubeStudio.swiftpm を開き、Signing & Capabilities で"
echo "  Apple ID の Team を選択 → USB接続した iPad を選んで ⌘R で実行してください。"
