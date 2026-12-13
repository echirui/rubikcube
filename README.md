# GAN Cube Studio (macOS / iPadOS)

**GAN i4 Maglev 3x3**（GAN Gen4 Bluetoothプロトコル対応、Gen3 / Gen2自動フォールバック対応）と連携してスピードキューブの練習ができるネイティブ macOS / iPadOS アプリ（SwiftUI + CoreBluetooth + SceneKit + Swift Charts）です。

## 主な機能

1. **GAN i4 Maglev 3x3 ネイティブBluetooth接続**
   - `CoreBluetooth` により BLE 広告パケット（Manufacturer Data）から暗号復号用の **MACアドレスを自動取得**（手動編集・保存にも対応）
   - AES-128-CBC 暗号通信・紛失ムーブのリカバリ（`MOVE_HISTORY`）・バッテリー残量・FW/HW情報・盤面強制同期・完成状態リセットに対応
   - 物理キューブが手元にない場合でも全機能を試せる **仮想キューブ操作パッド** を内蔵
2. **リアルタイム3Dキューブ表示 & ジャイロ連動**
   - SceneKit による滑らかな回転アニメーション付き3D表示
   - GAN i4 Maglev のジャイロ四元数に連動したリアルタイム姿勢追従＋「正面リセット（キャリブレーション）」機能
3. **スクランブルガイド & オートタイマー & CFOPステップ分析**
   - WCA準拠の20手スクランブル生成とリアルタイム進捗ガイド（`R2` の半回転検出、ミス時の戻し手順の自動表示）
   - インスペクション後の **1手目で自動スタート → 完成瞬間に自動ストップ**
   - 任意のクロス色（カラーニュートラル対応）で **Cross / F2L (4ペア進捗) / OLL / PLL** を自動分析（各ステップのタイム・手数・TPS・手順リコンストラクション）
4. **手順ドリル（OLL / PLL / F2L）**
   - 全21 PLL・主要 OLL（2-Look完備＋主要1-Look）・基本 F2L の45手順を収録
   - 2Dトップレイヤー図付きで「手順スピード練習（連続反復）」「セットアップ付き実践（逆手順セットアップ→計測）」「ランダム出題」に対応
5. **統計・履歴グラフ & CSVエクスポート**
   - Best / Ao5 / Ao12 / 平均タイム / 平均 TPS
   - Swift Charts によるタイム推移グラフ（Single & Ao5）と CFOP 平均配分グラフ
   - ソルブ履歴の永続保存（`~/Library/Application Support/GANCubeStudio/`）および CSV 出力

## ビルドと起動方法（macOS）

> **重要**: macOS の Bluetooth 権限（`NSBluetoothAlwaysUsageDescription`）を有効にするため、`swift run` ではなくバンドル済みの `.app` から起動してください。

```bash
# macOS アプリをビルドして .app バンドルを作成
./scripts/build-app.sh release

# macOS アプリを起動
open "build/GAN Cube Studio.app"
```

## iPad での起動方法（2通り）

まず iPad 向けアプリパッケージ（`build/GANCubeStudio.swiftpm`）を生成します：

```bash
./scripts/build-ipad-swiftpm.sh
```

### 方法A：Xcode 不要・iPad の「Swift Playgrounds」アプリでそのまま起動（一番手軽）
1. iPad の App Store から Apple 純正の **Swift Playgrounds**（無料）をインストールします。
2. Mac から `build/GANCubeStudio.swiftpm` を **AirDrop** または **iCloud Drive** で iPad に送ります。
3. iPad で `GANCubeStudio.swiftpm` をタップして Swift Playgrounds で開き、右上の **実行（▶）** を押すと iPad 上で起動します（Bluetooth 権限プロンプトが出たら許可してください）。

### 方法B：Xcode から iPad 実機へ通常アプリとしてインストール
1. Mac の App Store から **Xcode**（無料）をインストールし、`Settings > Accounts` に Apple ID を登録します。
2. iPad を Mac に USB 接続し、iPad の `設定 > プライバシーとセキュリティ > デベロッパモード` をオンにします。
3. Xcode で `build/GANCubeStudio.swiftpm` を開き、ターゲットに iPad を選んで **⌘R（Run）** でホーム画面にアプリとしてインストールできます。

### GAN i4 Maglev 3x3 との接続手順

1. `open "build/GAN Cube Studio.app"` でアプリを起動します（初回は macOS の Bluetooth 許可ダイアログで「許可」を押してください）。
2. サイドバーの **「スキャンして接続」** または **「デバイス設定」** タブの **「GANキューブをスキャン」** をクリックします。
3. **GAN i4 Maglev のいずれかの面を1回回してスリープ解除**します（スマホの Cube Station 等に自動接続されている場合は一時的に切断してください）。
4. リストに表示されたキューブの **「接続」** をクリックします（MACアドレスは自動取得されます）。
5. 物理キューブの配色と3D表示がずれている場合は、物理キューブを完成状態にして **「キューブ内部を完成状態にリセット」** を押してください。

## Web版（Rust + WebAssembly + React + TypeScript + Three.js）

`web/` ディレクトリに、**Rust（`cube-wasm`）＋ WebAssembly ＋ React ＋ TypeScript ＋ Three.js ＋ Web Bluetooth** で動作する Web版を収録しています。

```bash
cd web

# Rust クレートのテスト実行
cd cube-wasm && cargo test --release && cd ..

# WASM の再ビルド（Rust コード変更時）
npm run build:wasm

# 開発サーバーを起動（http://localhost:5173）
npm run dev

# 本番ビルド（web/dist/ に出力）
npm run build
```

- **Mac / Windows / Android**: Google Chrome または Microsoft Edge で開くと Web Bluetooth 経由で GAN i4 Maglev 3x3 に接続できます。
- **iPad / iPhone**: 標準 Safari は Web Bluetooth 非対応のため、App Store の **Bluefy ブラウザ** から開いてください。

## テスト実行（Swift）

```bash
swift test
```
