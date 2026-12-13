import SwiftUI
#if os(macOS)
import AppKit
#endif
#if canImport(GANCubeCore)
import GANCubeCore
#endif

@main
struct GANCubeStudioApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    #endif
    @StateObject private var vm = AppViewModel()

    var body: some Scene {
        WindowGroup("GAN Cube Studio") {
            MainContentView(vm: vm)
            #if os(macOS)
                .frame(minWidth: 1040, minHeight: 700)
            #endif
        }
        .commands {
            CommandMenu("キューブ操作") {
                Button("新規スクランブル") {
                    vm.generateNewScramble()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("ジャイロ正面リセット") {
                    vm.calibrateGyro()
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("キューブ状態同期") {
                    vm.bluetooth.requestSyncFacelets()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Divider()

                Button("GANキューブをスキャン") {
                    vm.selectedTab = .device
                    vm.bluetooth.startScanning()
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])
            }
        }
    }
}

#if os(macOS)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
#endif

struct MainContentView: View {
    @ObservedObject var vm: AppViewModel

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "cube.fill")
                        .font(.title2)
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("GAN Cube Studio")
                            .font(.headline)
                        Text("for GAN i4 Maglev")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

                List(selection: Binding<AppTab?>(
                    get: { vm.selectedTab },
                    set: { if let tab = $0 { vm.selectedTab = tab } }
                )) {
                    ForEach(AppTab.allCases) { tab in
                        Label(tab.rawValue, systemImage: tab.icon)
                            .tag(tab)
                    }
                }
                .listStyle(.sidebar)

                Spacer(minLength: 8)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(vm.bluetooth.status.isConnected ? Color.green : (vm.bluetooth.status.isReconnecting ? Color.yellow : Color.orange))
                            .frame(width: 8, height: 8)
                        Text(vm.bluetooth.status.isConnected
                            ? (vm.bluetooth.connectedDeviceName ?? "接続済み")
                            : (vm.bluetooth.status.isReconnecting ? "再接続待機中..." : "キューブ未接続"))
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Spacer()
                        if let bat = vm.bluetooth.batteryLevel {
                            Text("\(bat)%")
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if vm.bluetooth.status.isConnected {
                        HStack(spacing: 6) {
                            if let gen = vm.bluetooth.activeGeneration {
                                Text(gen.rawValue)
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.blue.opacity(0.18), in: Capsule())
                            }
                            if vm.bluetooth.gyroActive {
                                Text("Gyro")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.green.opacity(0.18), in: Capsule())
                                    .foregroundStyle(.green)
                            }
                            Spacer()
                            Button("切断") {
                                vm.bluetooth.disconnect()
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.red)
                            .font(.caption2)
                        }
                    } else if vm.bluetooth.status.isReconnecting {
                        HStack {
                            Text("回すと自動復帰")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("停止") {
                                vm.bluetooth.disconnect()
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.red)
                            .font(.caption2)
                        }
                    } else {
                        if vm.bluetooth.hasLastKnownCube {
                            Button {
                                vm.bluetooth.reconnectLastCube()
                            } label: {
                                Label("前回のキューブに接続", systemImage: "arrow.clockwise")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                        Button {
                            vm.selectedTab = .device
                            vm.bluetooth.startScanning()
                        } label: {
                            Label("スキャンして接続", systemImage: "dot.radiowaves.left.and.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 225, max: 250)
        } detail: {
            switch vm.selectedTab {
            case .timer:
                TimerPracticeView(vm: vm)
            case .guide:
                GuideModeView(vm: vm)
            case .drills:
                AlgorithmDrillView(vm: vm)
            case .stats:
                StatsHistoryView(vm: vm)
            case .device:
                DeviceSettingsView(vm: vm)
            }
        }
    }
}
