import Foundation
import CoreBluetooth
import Combine

public struct DiscoveredGanCube: Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public var rssi: Int
    public var extractedMAC: String?
    public var lastSeen: Date
}

public enum ConnectionStatus: Equatable {
    case bluetoothUnavailable(String)
    case disconnected
    case scanning
    case connecting(String)
    case reconnecting(String)
    case connected(String)
    case error(String)

    public var label: String {
        switch self {
        case .bluetoothUnavailable(let reason): return "Bluetooth利用不可: \(reason)"
        case .disconnected: return "未接続"
        case .scanning: return "スキャン中..."
        case .connecting(let name): return "\(name) に接続中..."
        case .reconnecting(let name): return "\(name) へ再接続待機中（キューブを回すと自動復帰）"
        case .connected(let name): return "接続済み: \(name)"
        case .error(let msg): return "エラー: \(msg)"
        }
    }

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    public var isReconnecting: Bool {
        if case .reconnecting = self { return true }
        return false
    }
}

/// Manages CoreBluetooth discovery, connection, MAC extraction, serialized GATT writes,
/// automatic reconnection, and strictly-ordered FIFO packet decoding for GAN Gen2/Gen3/Gen4 cubes.
@MainActor
public final class GanBluetoothManager: NSObject, ObservableObject, GanRawTransport {
    @Published public private(set) var status: ConnectionStatus = .disconnected
    @Published public private(set) var bluetoothState: CBManagerState = .unknown
    @Published public private(set) var discoveredCubes: [DiscoveredGanCube] = []
    @Published public private(set) var isScanning: Bool = false

    @Published public private(set) var connectedDeviceName: String?
    @Published public private(set) var connectedMAC: String?
    @Published public private(set) var activeGeneration: GanProtocolGeneration?
    @Published public private(set) var batteryLevel: Int?
    @Published public private(set) var hardwareInfo: GanCubeHardwarePayload?
    @Published public private(set) var gyroActive: Bool = false
    /// Throttled (~4Hz) gyro snapshot for Device Settings debug display only.
    @Published public private(set) var displayGyro: GanQuaternion = .identity
    public var publishDebugGyro: Bool = false
    @Published public private(set) var debugLogs: [String] = []
    @Published public var autoReconnectEnabled: Bool = true
    @Published public private(set) var lastKnownCubeName: String?

    /// High-frequency (60Hz) gyro stream for SceneKit — bypasses SwiftUI objectWillChange completely!
    public let gyroSubject = CurrentValueSubject<GanQuaternion, Never>(.identity)

    /// Stream of decoded GAN cube events (MOVE, FACELETS, BATTERY, HARDWARE, DISCONNECT).
    /// Note: GYRO events are routed exclusively via `gyroSubject` to prevent 60Hz SwiftUI stalls.
    public let eventSubject = PassthroughSubject<GanCubeEvent, Never>()

    private let savedMACsKey = "GANCubeStudio.savedMACs"
    private let lastPeripheralIdKey = "GANCubeStudio.lastPeripheralId"
    private let lastPeripheralNameKey = "GANCubeStudio.lastPeripheralName"

    private var centralManager: CBCentralManager!
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var activePeripheral: CBPeripheral?
    private var commandCharacteristic: CBCharacteristic?
    private var stateCharacteristic: CBCharacteristic?

    private var encrypter: GanCubeEncrypter?
    private var driver: GanProtocolDriver?
    private var pendingMAC: String?
    private var isManualDisconnect: Bool = false

    // Serialized GATT write queue to avoid overwhelming GAN i4 BLE stack
    private var writeQueue: [[UInt8]] = []
    private var isDrainingWriteQueue: Bool = false
    private var writeDrainTimer: Timer?

    private var keepAliveTimer: Timer?
    private var scanTimeoutTimer: Timer?
    private var unrecognizedPacketCount: Int = 0
    private var lastDisplayGyroUpdateMs: Int64 = 0
    private var lastRSSIUpdateById: [UUID: Date] = [:]

    public override init() {
        super.init()
        lastKnownCubeName = UserDefaults.standard.string(forKey: lastPeripheralNameKey)
        // DispatchQueue.main guarantees strict FIFO ordering of all CoreBluetooth delegate callbacks.
        centralManager = CBCentralManager(delegate: self, queue: DispatchQueue.main)
    }

    // MARK: - Saved Device / MAC Helpers

    public func savedMAC(for id: UUID) -> String? {
        let map = UserDefaults.standard.dictionary(forKey: savedMACsKey) as? [String: String] ?? [:]
        return map[id.uuidString]
    }

    public func saveMAC(_ mac: String, for id: UUID) {
        var map = UserDefaults.standard.dictionary(forKey: savedMACsKey) as? [String: String] ?? [:]
        map[id.uuidString] = mac.uppercased()
        UserDefaults.standard.set(map, forKey: savedMACsKey)
        if let idx = discoveredCubes.firstIndex(where: { $0.id == id }) {
            discoveredCubes[idx].extractedMAC = mac.uppercased()
        }
    }

    public var hasLastKnownCube: Bool {
        guard let idStr = UserDefaults.standard.string(forKey: lastPeripheralIdKey),
              let uuid = UUID(uuidString: idStr) else { return false }
        return savedMAC(for: uuid) != nil
    }

    private func log(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let line = "[\(formatter.string(from: Date()))] \(message)"
        debugLogs.insert(line, at: 0)
        if debugLogs.count > 150 {
            debugLogs.removeLast(debugLogs.count - 150)
        }
    }

    // MARK: - Public Controls

    public func startScanning() {
        guard centralManager.state == .poweredOn else {
            status = .bluetoothUnavailable(stateDescription(centralManager.state))
            return
        }
        if status.isReconnecting, let peripheral = activePeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
            activePeripheral = nil
        }
        discoveredCubes.removeAll()
        peripheralsById.removeAll()
        lastRSSIUpdateById.removeAll()
        isScanning = true
        if !status.isConnected {
            status = .scanning
        }
        centralManager.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        scanTimeoutTimer?.invalidate()
        scanTimeoutTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isScanning else { return }
                self.stopScanning()
                self.log("スキャンを自動停止しました（30秒経過）")
            }
        }
        log("BLEスキャンを開始しました（GAN i4 Maglevを少し回してスリープ解除してください）")
    }

    public func stopScanning() {
        scanTimeoutTimer?.invalidate()
        scanTimeoutTimer = nil
        centralManager.stopScan()
        isScanning = false
        if case .scanning = status {
            status = .disconnected
        }
    }

    public func reconnectLastCube() {
        guard centralManager.state == .poweredOn else {
            status = .bluetoothUnavailable(stateDescription(centralManager.state))
            return
        }
        guard let idStr = UserDefaults.standard.string(forKey: lastPeripheralIdKey),
              let uuid = UUID(uuidString: idStr),
              let mac = savedMAC(for: uuid) else {
            startScanning()
            return
        }
        let retrieved = centralManager.retrievePeripherals(withIdentifiers: [uuid])
        guard let peripheral = retrieved.first else {
            startScanning()
            return
        }

        let name = peripheral.name ?? lastKnownCubeName ?? "GAN Cube"
        stopScanning()
        isManualDisconnect = false
        pendingMAC = mac
        activePeripheral = peripheral
        peripheral.delegate = self
        status = .reconnecting(name)
        log("前回のキューブ \(name) への自動接続を待機中...（1回回すと接続されます）")
        centralManager.connect(peripheral, options: nil)
    }

    public func connect(to cube: DiscoveredGanCube, manualMAC: String? = nil) {
        guard let peripheral = peripheralsById[cube.id] else {
            status = .error("デバイスが見つかりません。再スキャンしてください。")
            return
        }

        let resolvedMAC = manualMAC?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? cube.extractedMAC
            ?? savedMAC(for: cube.id)

        guard let mac = resolvedMAC else {
            status = .error("MACアドレスを取得できませんでした。手動でMACアドレスを入力してください。")
            return
        }

        do {
            _ = try GanCubeEncrypter.salt(fromMACAddress: mac)
        } catch {
            status = .error(error.localizedDescription)
            return
        }

        stopScanning()
        saveMAC(mac, for: cube.id)
        UserDefaults.standard.set(cube.id.uuidString, forKey: lastPeripheralIdKey)
        UserDefaults.standard.set(cube.name, forKey: lastPeripheralNameKey)
        lastKnownCubeName = cube.name

        isManualDisconnect = false
        pendingMAC = mac
        activePeripheral = peripheral
        peripheral.delegate = self
        status = .connecting(cube.name)
        log("\(cube.name) (MAC: \(mac)) に接続中...")
        centralManager.connect(peripheral, options: nil)
    }

    public func disconnect() {
        isManualDisconnect = true
        stopTimersAndWriteQueue()
        if let peripheral = activePeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
        }
        cleanupConnectionState(keepPeripheralForReconnect: false)
        status = .disconnected
        log("手動で切断しました")
    }

    public func sendCommand(_ command: GanCubeCommand) {
        guard let driver, let message = driver.createCommandMessage(command) else { return }
        sendRawCommand(message)
    }

    public func requestSyncFacelets() {
        sendCommand(.requestFacelets)
        log("キューブ状態の同期を要求しました")
    }

    public func requestResetCubeSolved() {
        sendCommand(.requestReset)
        log("キューブ内部状態を完成状態にリセットしました")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.sendCommand(.requestFacelets)
        }
    }

    // MARK: - GanRawTransport (Serialized Paced Write Queue)

    public func sendRawCommand(_ bytes: [UInt8]) {
        guard activePeripheral != nil, commandCharacteristic != nil, encrypter != nil else { return }
        // Cap queue to avoid unbounded buildup
        if writeQueue.count >= 8 {
            writeQueue.removeFirst()
        }
        writeQueue.append(bytes)
        drainWriteQueueIfNeeded()
    }

    private func drainWriteQueueIfNeeded() {
        guard !isDrainingWriteQueue, !writeQueue.isEmpty else { return }
        guard let peripheral = activePeripheral,
              peripheral.state == .connected,
              let characteristic = commandCharacteristic,
              let encrypter else {
            writeQueue.removeAll()
            return
        }

        isDrainingWriteQueue = true
        let nextPlain = writeQueue.removeFirst()
        do {
            let encrypted = try encrypter.encrypt(nextPlain)
            // Prefer writeWithoutResponse if supported (lower latency & no ACK stall on GAN Gen4),
            // otherwise writeWithResponse.
            let writeType: CBCharacteristicWriteType = characteristic.properties.contains(.writeWithoutResponse)
                ? .withoutResponse : .withResponse
            peripheral.writeValue(Data(encrypted), for: characteristic, type: writeType)
        } catch {
            log("コマンド暗号化エラー: \(error.localizedDescription)")
        }

        // Space outgoing GATT writes by 85ms so the GAN BLE firmware never drops commands
        writeDrainTimer?.invalidate()
        writeDrainTimer = Timer.scheduledTimer(withTimeInterval: 0.085, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isDrainingWriteQueue = false
                self.drainWriteQueueIfNeeded()
            }
        }
    }

    public func requestDisconnect() {
        // Triggered when cube sends 0xEA sleep/disconnect packet — allow auto-reconnect!
        log("キューブからスリープ/切断通知を受信しました")
        if let peripheral = activePeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
        }
    }

    // MARK: - Internals

    private func stopTimersAndWriteQueue() {
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        writeDrainTimer?.invalidate()
        writeDrainTimer = nil
        writeQueue.removeAll()
        isDrainingWriteQueue = false
    }

    private func cleanupConnectionState(keepPeripheralForReconnect: Bool) {
        if !keepPeripheralForReconnect {
            activePeripheral = nil
        }
        commandCharacteristic = nil
        stateCharacteristic = nil
        encrypter = nil
        driver = nil
        connectedDeviceName = nil
        connectedMAC = nil
        activeGeneration = nil
        batteryLevel = nil
        hardwareInfo = nil
        gyroActive = false
        unrecognizedPacketCount = 0
    }

    private func startInitialHandshake() {
        // Queue initial state, hardware info, and battery requests cleanly through paced write queue
        sendCommand(.requestFacelets)
        sendCommand(.requestHardware)
        sendCommand(.requestBattery)

        keepAliveTimer?.invalidate()
        // Gentle 25s battery poll acts as keep-alive and refreshes battery level
        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: 25.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.status.isConnected else { return }
                self.sendCommand(.requestBattery)
            }
        }
    }

    private func stateDescription(_ state: CBManagerState) -> String {
        switch state {
        case .poweredOn: return "有効"
        case .poweredOff: return "Bluetoothがオフです"
        case .unauthorized: return "Bluetooth権限がありません（設定 > プライバシーとセキュリティ > Bluetooth を確認）"
        case .unsupported: return "Bluetooth LE非対応"
        case .resetting: return "リセット中"
        case .unknown: return "初期化中"
        @unknown default: return "不明"
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension GanBluetoothManager: CBCentralManagerDelegate {
    nonisolated public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            let state = central.state
            self.bluetoothState = state
            if state == .poweredOn {
                if case .bluetoothUnavailable = self.status {
                    self.status = .disconnected
                }
                self.log("Bluetoothの準備が完了しました")
            } else {
                self.stopScanning()
                self.stopTimersAndWriteQueue()
                self.status = .bluetoothUnavailable(self.stateDescription(state))
            }
        }
    }

    nonisolated public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        MainActor.assumeIsolated {
            let localName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
            let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
            let manufacturerData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data

            let matchesName = GanDefinitions.namePrefixes.contains { localName.hasPrefix($0) }
            let matchesService = serviceUUIDs.contains { GanDefinitions.allServiceUUIDs.contains($0) }
            let matchesMfg = manufacturerData.map { GanCubeEncrypter.isGanManufacturerData($0) } ?? false

            guard matchesName || matchesService || (matchesMfg && !localName.isEmpty) else { return }

            let extractedMAC = manufacturerData.flatMap { GanCubeEncrypter.extractMAC(fromManufacturerData: $0) }
            let displayName = localName.isEmpty ? "GAN Cube" : localName
            let rssiValue = RSSI.intValue

            self.peripheralsById[peripheral.identifier] = peripheral
            let mac = extractedMAC ?? self.savedMAC(for: peripheral.identifier)
            let now = Date()

            if let idx = self.discoveredCubes.firstIndex(where: { $0.id == peripheral.identifier }) {
                // Throttle RSSI UI updates to 1 Hz per device to keep UI smooth
                let lastUp = self.lastRSSIUpdateById[peripheral.identifier] ?? .distantPast
                let macChanged = (mac != nil && self.discoveredCubes[idx].extractedMAC != mac)
                if macChanged || now.timeIntervalSince(lastUp) >= 1.0 {
                    self.lastRSSIUpdateById[peripheral.identifier] = now
                    self.discoveredCubes[idx].rssi = rssiValue
                    self.discoveredCubes[idx].lastSeen = now
                    if let mac { self.discoveredCubes[idx].extractedMAC = mac }
                }
            } else {
                self.lastRSSIUpdateById[peripheral.identifier] = now
                let discovered = DiscoveredGanCube(
                    id: peripheral.identifier,
                    name: displayName,
                    rssi: rssiValue,
                    extractedMAC: mac,
                    lastSeen: now
                )
                self.discoveredCubes.append(discovered)
                self.log("発見: \(displayName) (RSSI: \(rssiValue), MAC: \(mac ?? "未取得"))")
            }
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            self.log("GATT接続完了。サービスを検索中...")
            peripheral.delegate = self
            peripheral.discoverServices(GanDefinitions.allServiceUUIDs)
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            let msg = error?.localizedDescription ?? "接続失敗"
            self.stopTimersAndWriteQueue()
            self.log("接続エラー: \(msg)")
            if self.autoReconnectEnabled && !self.isManualDisconnect && self.pendingMAC != nil {
                let name = peripheral.name ?? self.lastKnownCubeName ?? "GAN Cube"
                self.cleanupConnectionState(keepPeripheralForReconnect: true)
                self.status = .reconnecting(name)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let self, self.status.isReconnecting, let p = self.activePeripheral else { return }
                    self.centralManager.connect(p, options: nil)
                }
            } else {
                self.cleanupConnectionState(keepPeripheralForReconnect: false)
                self.status = .error(msg)
            }
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            self.stopTimersAndWriteQueue()
            let wasConnected = self.status.isConnected
            let devName = self.connectedDeviceName ?? peripheral.name ?? self.lastKnownCubeName ?? "GAN Cube"

            if let error {
                self.log("切断されました: \(error.localizedDescription)")
            } else if !self.isManualDisconnect {
                self.log("キューブとの接続が切れました（スリープまたは電波干渉）")
            }

            if wasConnected {
                self.eventSubject.send(.disconnect(timestampMs: GanProtocolUtils.nowMs()))
            }

            if self.autoReconnectEnabled && !self.isManualDisconnect && self.pendingMAC != nil && self.bluetoothState == .poweredOn {
                // Keep peripheral reference and immediately arm CoreBluetooth auto-reconnect!
                self.cleanupConnectionState(keepPeripheralForReconnect: true)
                self.activePeripheral = peripheral
                self.status = .reconnecting(devName)
                self.log("自動再接続を待機中...（\(devName) を少し回すと即復帰します）")
                self.centralManager.connect(peripheral, options: nil)
            } else {
                self.cleanupConnectionState(keepPeripheralForReconnect: false)
                self.status = .disconnected
            }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension GanBluetoothManager: CBPeripheralDelegate {
    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            if let error {
                self.status = .error("サービス検索失敗: \(error.localizedDescription)")
                return
            }
            guard let services = peripheral.services, !services.isEmpty else {
                peripheral.discoverServices(nil)
                return
            }

            for service in services {
                if service.uuid == GanDefinitions.gen4Service {
                    self.setupProtocol(.gen4, peripheral: peripheral, service: service)
                    return
                } else if service.uuid == GanDefinitions.gen3Service {
                    self.setupProtocol(.gen3, peripheral: peripheral, service: service)
                    return
                } else if service.uuid == GanDefinitions.gen2Service {
                    self.setupProtocol(.gen2, peripheral: peripheral, service: service)
                    return
                }
            }

            self.status = .error("対応するGANプロトコルサービスが見つかりませんでした")
            self.log("非対応サービスのみ検出: \(services.map { $0.uuid.uuidString }.joined(separator: ", "))")
        }
    }

    private func setupProtocol(_ gen: GanProtocolGeneration, peripheral: CBPeripheral, service: CBService) {
        guard let mac = pendingMAC else {
            status = .error("MACアドレスが設定されていません")
            return
        }
        let isMoYu = (peripheral.name ?? "").hasPrefix("AiCube")
        do {
            encrypter = try GanCubeEncrypter(macAddress: mac, isMoYuAI: isMoYu)
        } catch {
            status = .error(error.localizedDescription)
            return
        }

        activeGeneration = gen
        switch gen {
        case .gen4:
            driver = GanGen4ProtocolDriver()
            peripheral.discoverCharacteristics(
                [GanDefinitions.gen4CommandCharacteristic, GanDefinitions.gen4StateCharacteristic],
                for: service
            )
        case .gen3:
            driver = GanGen3ProtocolDriver()
            peripheral.discoverCharacteristics(
                [GanDefinitions.gen3CommandCharacteristic, GanDefinitions.gen3StateCharacteristic],
                for: service
            )
        case .gen2:
            driver = GanGen2ProtocolDriver()
            peripheral.discoverCharacteristics(
                [GanDefinitions.gen2CommandCharacteristic, GanDefinitions.gen2StateCharacteristic],
                for: service
            )
        }
        log("プロトコル検出: GAN \(gen.rawValue)")
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            if let error {
                self.status = .error("キャラクタリスティック検索失敗: \(error.localizedDescription)")
                return
            }
            guard let chars = service.characteristics else { return }

            for ch in chars {
                switch ch.uuid {
                case GanDefinitions.gen4CommandCharacteristic,
                     GanDefinitions.gen3CommandCharacteristic,
                     GanDefinitions.gen2CommandCharacteristic:
                    self.commandCharacteristic = ch
                case GanDefinitions.gen4StateCharacteristic,
                     GanDefinitions.gen3StateCharacteristic,
                     GanDefinitions.gen2StateCharacteristic:
                    self.stateCharacteristic = ch
                default:
                    break
                }
            }

            guard let stateChar = self.stateCharacteristic, self.commandCharacteristic != nil else {
                self.status = .error("コマンド/状態キャラクタリスティックが見つかりません")
                return
            }

            // Enable notifications and WAIT for didUpdateNotificationStateFor before sending commands!
            peripheral.setNotifyValue(true, for: stateChar)
            self.log("通知の有効化を待機中...")
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            if let error {
                self.log("通知有効化エラー: \(error.localizedDescription)")
                self.status = .error("通知の有効化に失敗: \(error.localizedDescription)")
                return
            }
            guard characteristic.isNotifying else { return }

            let devName = peripheral.name ?? self.lastKnownCubeName ?? "GAN Cube"
            self.connectedDeviceName = devName
            self.connectedMAC = self.pendingMAC
            self.status = .connected(devName)
            self.log("接続確立！初期状態を取得します...")
            self.startInitialHandshake()
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            if let error {
                self.log("コマンド送信エラー: \(error.localizedDescription)")
            }
        }
    }

    nonisolated public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard error == nil, let value = characteristic.value, value.count >= 16 else { return }
            guard let encrypter = self.encrypter, let driver = self.driver else { return }

            let rawBytes = Array(value)
            let timestampMs = GanProtocolUtils.nowMs()

            do {
                let decrypted = try encrypter.decrypt(rawBytes)
                let events = driver.handleStateEvent(transport: self, decryptedMessage: decrypted, timestampMs: timestampMs)
                if events.isEmpty {
                    self.unrecognizedPacketCount += 1
                    if self.unrecognizedPacketCount == 15 {
                        self.log("⚠️ 復号できないパケットが続いています。MACアドレスが正しいか確認してください。")
                    }
                } else {
                    self.unrecognizedPacketCount = 0
                }
                for event in events {
                    switch event {
                    case .gyro(let payload):
                        // High-frequency path: push straight to SceneKit with ZERO SwiftUI redraws!
                        self.gyroSubject.send(payload.quaternion)
                        if !self.gyroActive { self.gyroActive = true }
                        if self.publishDebugGyro && (timestampMs - self.lastDisplayGyroUpdateMs >= 250) {
                            self.lastDisplayGyroUpdateMs = timestampMs
                            self.displayGyro = payload.quaternion
                        }
                    case .battery(let level, _):
                        if self.batteryLevel != level {
                            self.batteryLevel = level
                        }
                        self.eventSubject.send(event)
                    case .hardware(let info):
                        self.hardwareInfo = info
                        self.log("HW: \(info.hardwareName) FW \(info.softwareVersion) / HW \(info.hardwareVersion)")
                        self.eventSubject.send(event)
                    case .move, .facelets, .disconnect:
                        self.eventSubject.send(event)
                    }
                }
            } catch {
                self.log("復号エラー: \(error.localizedDescription)")
            }
        }
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
