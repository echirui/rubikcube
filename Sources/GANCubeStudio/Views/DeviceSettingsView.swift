import SwiftUI

public struct DeviceSettingsView: View {
    @ObservedObject public var vm: AppViewModel

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Connection Banner
                connectionHeaderCard

                // Connected Device Details & Actions
                if vm.bluetooth.status.isConnected {
                    connectedDeviceCard
                }

                // BLE Scanner & Discovered Cubes List
                scannerCard

                // Virtual Cube Test Panel
                VStack(alignment: .leading, spacing: 10) {
                    Label("仮想キューブ・デバッグ操作", systemImage: "keyboard")
                        .font(.headline)
                    Text("物理キューブが手元にない場合でも、ボタンやキーボード操作で3D表示・タイマー・CFOP分析・手順ドリルを動作確認できます。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    VirtualMovePadView { move in
                        vm.applyIncomingMove(move)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))

                // BLE Debug Log
                debugLogCard
            }
            .padding(20)
        }
        .navigationTitle("デバイス設定 (GAN i4 Maglev)")
        .onAppear { vm.bluetooth.publishDebugGyro = true }
        .onDisappear { vm.bluetooth.publishDebugGyro = false }
        .sheet(item: $vm.editingMACForCube) { cube in
            VStack(spacing: 14) {
                Text("\(cube.name) のMACアドレスを手動指定")
                    .font(.headline)
                Text("通常はBLE広告パケットから自動取得されますが、取得できない場合や暗号復号に失敗する場合は AA:BB:CC:DD:EE:FF 形式で入力してください。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                TextField("AA:BB:CC:DD:EE:FF", text: $vm.manualMACInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))

                HStack {
                    Button("キャンセル") {
                        vm.editingMACForCube = nil
                    }
                    Spacer()
                    Button("保存して接続") {
                        let target = cube
                        let mac = vm.manualMACInput
                        vm.editingMACForCube = nil
                        vm.bluetooth.connect(to: target, manualMAC: mac)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
            #if os(macOS)
            .frame(width: 400)
            #endif
        }
    }

    private var connectionHeaderCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Image(systemName: vm.bluetooth.status.isConnected ? "cube.fill" : (vm.bluetooth.status.isReconnecting ? "arrow.triangle.2.circlepath" : "dot.radiowaves.left.and.right"))
                    .font(.system(size: 32))
                    .foregroundStyle(vm.bluetooth.status.isConnected ? .green : (vm.bluetooth.status.isReconnecting ? .orange : .blue))
                    .frame(width: 50, height: 50)
                    .background(
                        (vm.bluetooth.status.isConnected ? Color.green : (vm.bluetooth.status.isReconnecting ? Color.orange : Color.blue)).opacity(0.15),
                        in: RoundedRectangle(cornerRadius: 12)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(vm.bluetooth.status.label)
                        .font(.headline)
                    Text("対応プロトコル: GAN Gen4（GAN i4 Maglev 等）・Gen3・Gen2 自動判別 / 自動再接続・キープアライブ対応")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if vm.bluetooth.status.isConnected || vm.bluetooth.status.isReconnecting {
                    Button("切断", role: .destructive) {
                        vm.bluetooth.disconnect()
                    }
                    .buttonStyle(.bordered)
                } else if vm.bluetooth.isScanning {
                    Button("スキャン停止") {
                        vm.bluetooth.stopScanning()
                    }
                    .buttonStyle(.bordered)
                } else {
                    HStack(spacing: 8) {
                        if vm.bluetooth.hasLastKnownCube {
                            Button {
                                vm.bluetooth.reconnectLastCube()
                            } label: {
                                Label("前回のキューブに再接続", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(.bordered)
                        }
                        Button {
                            vm.bluetooth.startScanning()
                        } label: {
                            Label("スキャン", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }

            HStack {
                Toggle(
                    "切断時に自動で再接続を待機する（キューブのスリープ復帰に対応）",
                    isOn: Binding(
                        get: { vm.bluetooth.autoReconnectEnabled },
                        set: { vm.bluetooth.autoReconnectEnabled = $0 }
                    )
                )
                    .font(.caption)
                Spacer()
            }

            Text("ヒント: 他端末（iPhone の Cube Station 等）が裏で接続を奪うと不安定になります。練習中は他端末の Cube Station を完全に終了してください。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var connectedDeviceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("接続デバイス情報", systemImage: "info.circle.fill")
                    .font(.headline)
                if let gen = vm.bluetooth.activeGeneration {
                    Text("GAN \(gen.rawValue)")
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.blue.opacity(0.2), in: Capsule())
                        .foregroundStyle(.blue)
                }
                Spacer()
                if let battery = vm.bluetooth.batteryLevel {
                    Label("\(battery)%", systemImage: batteryIcon(battery))
                        .font(.system(.subheadline, design: .monospaced).bold())
                        .foregroundStyle(battery > 20 ? .green : .red)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                infoBox("デバイス名", vm.bluetooth.connectedDeviceName ?? "—")
                infoBox("MACアドレス", vm.bluetooth.connectedMAC ?? "—")
                infoBox("モデルID", vm.bluetooth.hardwareInfo?.hardwareName ?? "取得中...")
                infoBox("FWバージョン", vm.bluetooth.hardwareInfo?.softwareVersion ?? "—")
                infoBox("HWバージョン", vm.bluetooth.hardwareInfo?.hardwareVersion ?? "—")
                infoBox("ジャイロ", vm.bluetooth.gyroActive ? "アクティブ" : "待機中")
            }

            // Live Gyro Quaternion
            HStack(spacing: 12) {
                Text("ジャイロ四元数:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(String(
                    format: "w: %.2f  x: %.2f  y: %.2f  z: %.2f",
                    vm.bluetooth.displayGyro.w, vm.bluetooth.displayGyro.x, vm.bluetooth.displayGyro.y, vm.bluetooth.displayGyro.z
                ))
                .font(.system(.caption, design: .monospaced))
                Spacer()
                Button {
                    vm.calibrateGyro()
                } label: {
                    Label("正面キャリブレーション", systemImage: "scope")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 10) {
                Button {
                    vm.bluetooth.requestSyncFacelets()
                } label: {
                    Label("盤面状態を再同期", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.bordered)

                Button {
                    vm.bluetooth.requestResetCubeSolved()
                } label: {
                    Label("キューブ内部を完成状態にリセット", systemImage: "checkmark.seal")
                }
                .buttonStyle(.bordered)
                .help("物理キューブが完成しているのに3D表示がずれた時に実行します")
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var scannerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("検出されたスマートキューブ", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.headline)
                if vm.bluetooth.isScanning {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
                Text("※キューブの面を1回回すとスリープ解除されます")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if vm.bluetooth.discoveredCubes.isEmpty {
                Text(vm.bluetooth.isScanning
                    ? "GAN i4 Maglev を検索しています... キューブを少し回してください。"
                    : "「GANキューブをスキャン」を押して、GAN i4 Maglev を検出してください。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
            } else {
                ForEach(vm.bluetooth.discoveredCubes) { cube in
                    HStack(spacing: 12) {
                        Image(systemName: "cube.transparent")
                            .font(.title2)
                            .foregroundStyle(.blue)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(cube.name)
                                .font(.headline)
                            HStack(spacing: 10) {
                                Text("MAC: \(cube.extractedMAC ?? "未取得（手動入力可）")")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(cube.extractedMAC != nil ? .green : .orange)
                                Text("RSSI: \(cube.rssi) dBm")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        Button("MAC編集") {
                            vm.manualMACInput = cube.extractedMAC ?? ""
                            vm.editingMACForCube = cube
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("接続") {
                            if cube.extractedMAC != nil {
                                vm.bluetooth.connect(to: cube)
                            } else {
                                vm.manualMACInput = ""
                                vm.editingMACForCube = cube
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var debugLogCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Bluetooth通信ログ", systemImage: "terminal")
                .font(.headline)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if vm.bluetooth.debugLogs.isEmpty {
                        Text("ログはまだありません")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(vm.bluetooth.debugLogs.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 140)
            .padding(10)
            .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func infoBox(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private func batteryIcon(_ level: Int) -> String {
        switch level {
        case 76...100: return "battery.100"
        case 51...75: return "battery.75"
        case 26...50: return "battery.50"
        case 11...25: return "battery.25"
        default: return "battery.0"
        }
    }
}
