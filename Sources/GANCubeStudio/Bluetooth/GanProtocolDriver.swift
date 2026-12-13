import Foundation

// MARK: - Protocol Data Models

public enum GanCubeCommand: Sendable {
    case requestFacelets
    case requestHardware
    case requestBattery
    case requestReset
}

public struct GanCubeMovePayload: Sendable, Equatable {
    /// 0: U, 1: R, 2: F, 3: D, 4: L, 5: B
    public let face: Int
    /// 0: CW, 1: CCW
    public let direction: Int
    /// Standard notation like "R", "R'", "U", "U'"
    public let move: String
    /// Serial number (0...255 or 16-bit masked)
    public let serial: Int
    /// Host timestamp in milliseconds (nil for recovered missed moves)
    public let localTimestampMs: Int64?
    /// Cube hardware clock timestamp in milliseconds (nil for recovered Gen3/Gen4 moves)
    public let cubeTimestampMs: Int64?
    /// Event arrival timestamp in milliseconds
    public let timestampMs: Int64
}

public struct GanCubeStateArrays: Sendable, Equatable {
    public let cp: [Int]
    public let co: [Int]
    public let ep: [Int]
    public let eo: [Int]
}

public struct GanCubeFaceletsPayload: Sendable, Equatable {
    public let serial: Int
    public let facelets: String
    public let state: GanCubeStateArrays
    public let timestampMs: Int64
}

public struct GanQuaternion: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let z: Double
    public let w: Double

    public static let identity = GanQuaternion(x: 0, y: 0, z: 0, w: 1)
}

public struct GanAngularVelocity: Sendable, Equatable {
    public let x: Int
    public let y: Int
    public let z: Int
}

public struct GanCubeGyroPayload: Sendable, Equatable {
    /// Right-handed coordinate system: +X Red, +Y Blue, +Z White
    public let quaternion: GanQuaternion
    public let velocity: GanAngularVelocity
    public let timestampMs: Int64
}

public struct GanCubeHardwarePayload: Sendable, Equatable {
    public let hardwareName: String
    public let hardwareVersion: String
    public let softwareVersion: String
    public let productDate: String?
    public let gyroSupported: Bool
    public let timestampMs: Int64
}

public enum GanCubeEvent: Sendable {
    case move(GanCubeMovePayload)
    case facelets(GanCubeFaceletsPayload)
    case gyro(GanCubeGyroPayload)
    case battery(level: Int, timestampMs: Int64)
    case hardware(GanCubeHardwarePayload)
    case disconnect(timestampMs: Int64)
}

@MainActor
public protocol GanRawTransport: AnyObject {
    func sendRawCommand(_ bytes: [UInt8])
    func requestDisconnect()
}

@MainActor
public protocol GanProtocolDriver: AnyObject {
    var generation: GanProtocolGeneration { get }
    func createCommandMessage(_ command: GanCubeCommand) -> [UInt8]?
    func handleStateEvent(transport: GanRawTransport?, decryptedMessage: [UInt8], timestampMs: Int64) -> [GanCubeEvent]
}

// MARK: - Bit View Helper

public struct GanBitView {
    private let bytes: [UInt8]
    public var totalBits: Int { bytes.count * 8 }

    public init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    public func getBitWord(startBit: Int, bitLength: Int, littleEndian: Bool = false) -> Int {
        guard startBit >= 0, bitLength > 0, startBit + bitLength <= totalBits else {
            return 0
        }
        if bitLength <= 8 {
            return readBitsBigEndian(startBit: startBit, count: bitLength)
        } else if bitLength == 16 {
            let b0 = readBitsBigEndian(startBit: startBit, count: 8)
            let b1 = readBitsBigEndian(startBit: startBit + 8, count: 8)
            return littleEndian ? (b0 | (b1 << 8)) : ((b0 << 8) | b1)
        } else if bitLength == 32 {
            let b0 = readBitsBigEndian(startBit: startBit, count: 8)
            let b1 = readBitsBigEndian(startBit: startBit + 8, count: 8)
            let b2 = readBitsBigEndian(startBit: startBit + 16, count: 8)
            let b3 = readBitsBigEndian(startBit: startBit + 24, count: 8)
            if littleEndian {
                return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
            } else {
                return (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
            }
        }
        return 0
    }

    private func readBitsBigEndian(startBit: Int, count: Int) -> Int {
        var value = 0
        for i in 0..<count {
            let bitIndex = startBit + i
            let byteIndex = bitIndex >> 3
            let bitInByte = 7 - (bitIndex & 7)
            let bit = Int((bytes[byteIndex] >> bitInByte) & 1)
            value = (value << 1) | bit
        }
        return value
    }
}

// MARK: - Facelets & Helpers

public enum GanProtocolUtils {
    private static let faceChars: [Character] = ["U", "R", "F", "D", "L", "B"]

    private static let cornerFaceletMap: [[Int]] = [
        [8, 9, 20],   // URF
        [6, 18, 38],  // UFL
        [0, 36, 47],  // ULB
        [2, 45, 11],  // UBR
        [29, 26, 15], // DFR
        [27, 44, 24], // DLF
        [33, 53, 42], // DBL
        [35, 17, 51]  // DRB
    ]

    private static let edgeFaceletMap: [[Int]] = [
        [5, 10],  // UR
        [7, 19],  // UF
        [3, 37],  // UL
        [1, 46],  // UB
        [32, 16], // DR
        [28, 25], // DF
        [30, 43], // DL
        [34, 52], // DB
        [23, 12], // FR
        [21, 41], // FL
        [50, 39], // BL
        [48, 14]  // BR
    ]

    /// Converts CP/CO/EP/EO arrays to 54-char Kociemba facelets string ("URFDLB" order).
    /// Returns nil if the decoded arrays are out of bounds (e.g. wrong decryption key).
    public static func toKociembaFacelets(cp: [Int], co: [Int], ep: [Int], eo: [Int]) -> String? {
        guard cp.count == 8, co.count == 8, ep.count == 12, eo.count == 12 else { return nil }
        guard cp.allSatisfy({ (0..<8).contains($0) }),
              co.allSatisfy({ (0..<3).contains($0) }),
              ep.allSatisfy({ (0..<12).contains($0) }),
              eo.allSatisfy({ (0..<2).contains($0) }) else {
            return nil
        }

        var facelets = [Character](repeating: "U", count: 54)
        for i in 0..<54 {
            facelets[i] = faceChars[i / 9]
        }
        for i in 0..<8 {
            for p in 0..<3 {
                let targetIdx = cornerFaceletMap[i][(p + co[i]) % 3]
                let sourceFace = cornerFaceletMap[cp[i]][p] / 9
                facelets[targetIdx] = faceChars[sourceFace]
            }
        }
        for i in 0..<12 {
            for p in 0..<2 {
                let targetIdx = edgeFaceletMap[i][(p + eo[i]) % 2]
                let sourceFace = edgeFaceletMap[ep[i]][p] / 9
                facelets[targetIdx] = faceChars[sourceFace]
            }
        }
        return String(facelets)
    }

    public static func moveNotation(face: Int, direction: Int) -> String {
        guard face >= 0 && face < faceChars.count else { return "" }
        let suffix = (direction == 1) ? "'" : ""
        return "\(faceChars[face])\(suffix)"
    }

    public static func decodeSignedMag16(_ raw: Int) -> Double {
        let sign: Double = (raw >> 15) == 1 ? -1.0 : 1.0
        return sign * Double(raw & 0x7FFF) / Double(0x7FFF)
    }

    public static func decodeSignedMag4(_ raw: Int) -> Int {
        let sign = (raw >> 3) == 1 ? -1 : 1
        return sign * (raw & 0x07)
    }

    public static func nowMs() -> Int64 {
        Int64(ProcessInfo.processInfo.systemUptime * 1000.0)
    }
}

// MARK: - GAN Gen4 Protocol Driver (GAN i4 Maglev, GAN 12 ui Maglev, GAN 14 ui FreePlay, etc.)

public final class GanGen4ProtocolDriver: GanProtocolDriver {
    public let generation: GanProtocolGeneration = .gen4

    private var serial: Int = -1
    private var lastSerial: Int = -1
    private var lastLocalTimestampMs: Int64?
    private var lastHistoryRequestMs: Int64 = 0
    private var moveBuffer: [GanCubeMovePayload] = []

    private var hwInfo: [Int: String] = [:]
    private var gyroObserved: Bool = false
    private var hardwareInfoEmitted: Bool = false

    public init() {}

    public func createCommandMessage(_ command: GanCubeCommand) -> [UInt8]? {
        var msg = [UInt8](repeating: 0, count: 20)
        switch command {
        case .requestFacelets:
            msg.replaceSubrange(0..<6, with: [0xDD, 0x04, 0x00, 0xED, 0x00, 0x00])
        case .requestHardware:
            hwInfo = [:]
            hardwareInfoEmitted = false
            msg.replaceSubrange(0..<5, with: [0xDF, 0x03, 0x00, 0x00, 0x00])
        case .requestBattery:
            msg.replaceSubrange(0..<6, with: [0xDD, 0x04, 0x00, 0xEF, 0x00, 0x00])
        case .requestReset:
            let resetBytes: [UInt8] = [
                0xD2, 0x0D, 0x05, 0x39, 0x77, 0x00, 0x00, 0x01,
                0x23, 0x45, 0x67, 0x89, 0xAB, 0x00, 0x00, 0x00
            ]
            msg.replaceSubrange(0..<resetBytes.count, with: resetBytes)
        }
        return msg
    }

    private func requestMoveHistory(transport: GanRawTransport?, serial: Int, count: Int) {
        guard let transport else { return }
        let now = GanProtocolUtils.nowMs()
        // Rate-limit history requests so rapid turning never floods the GAN BLE command buffer
        guard now - lastHistoryRequestMs >= 300 else { return }
        lastHistoryRequestMs = now

        var adjSerial = serial & 0xFF
        var adjCount = count
        if adjSerial % 2 == 0 {
            adjSerial = (adjSerial - 1) & 0xFF
        }
        if adjCount % 2 == 1 {
            adjCount += 1
        }
        adjCount = min(adjCount, adjSerial + 1)
        guard adjCount > 0 else { return }

        var msg = [UInt8](repeating: 0, count: 20)
        msg.replaceSubrange(0..<6, with: [0xD1, 0x04, UInt8(adjSerial), 0, UInt8(adjCount), 0])
        transport.sendRawCommand(msg)
    }

    private func evictMoveBuffer(transport: GanRawTransport?) -> [GanCubeEvent] {
        var evicted: [GanCubeEvent] = []
        while let head = moveBuffer.first {
            let diff = lastSerial == -1 ? 1 : ((head.serial - lastSerial) & 0xFF)
            if diff > 1 {
                if let transport {
                    requestMoveHistory(transport: transport, serial: head.serial, count: diff)
                }
                break
            } else {
                moveBuffer.removeFirst()
                evicted.append(.move(head))
                lastSerial = head.serial
            }
        }
        // Never kill the BLE connection on buffer desync; instead flush & resync facelets cleanly!
        if moveBuffer.count > 12 {
            if let newest = moveBuffer.last {
                lastSerial = newest.serial
            }
            moveBuffer.removeAll()
            if let transport, let syncMsg = createCommandMessage(.requestFacelets) {
                transport.sendRawCommand(syncMsg)
            }
        }
        return evicted
    }

    private func isSerialInRange(start: Int, end: Int, serial: Int, closedStart: Bool = false, closedEnd: Bool = false) -> Bool {
        let endMinusStart = (end - start) & 0xFF
        let serialMinusStart = (serial - start) & 0xFF
        let startMinusSerial = (start - serial) & 0xFF
        let endMinusSerial = (end - serial) & 0xFF
        return endMinusStart >= serialMinusStart
            && (closedStart || startMinusSerial > 0)
            && (closedEnd || endMinusSerial > 0)
    }

    private func injectMissedMoveToBuffer(_ move: GanCubeMovePayload) {
        if let head = moveBuffer.first {
            if moveBuffer.contains(where: { $0.serial == move.serial }) { return }
            if !isSerialInRange(start: lastSerial, end: head.serial, serial: move.serial) { return }
            if move.serial == ((head.serial - 1) & 0xFF) {
                moveBuffer.insert(move, at: 0)
            }
        } else {
            if isSerialInRange(start: lastSerial, end: serial, serial: move.serial, closedStart: false, closedEnd: true) {
                moveBuffer.insert(move, at: 0)
            }
        }
    }

    private func checkIfMoveMissed(transport: GanRawTransport?) {
        let diff = (serial - lastSerial) & 0xFF
        if diff > 0 && (serial & 0xFF) != 0 {
            let startSerial = moveBuffer.first?.serial ?? ((serial + 1) & 0xFF)
            requestMoveHistory(transport: transport, serial: startSerial, count: diff + 1)
        }
    }

    private func buildHardwareEvent(timestampMs: Int64) -> GanCubeEvent {
        let name = hwInfo[0xFC] ?? "GAN Gen4"
        let knownGyro = name.contains("GAN12ui") || name.contains("GAN14") || name.contains("GANi4") || name.contains("i4")
        return .hardware(GanCubeHardwarePayload(
            hardwareName: name,
            hardwareVersion: hwInfo[0xFE] ?? "?",
            softwareVersion: hwInfo[0xFD] ?? "?",
            productDate: hwInfo[0xFA],
            gyroSupported: gyroObserved || knownGyro,
            timestampMs: timestampMs
        ))
    }

    public func handleStateEvent(transport: GanRawTransport?, decryptedMessage: [UInt8], timestampMs: Int64) -> [GanCubeEvent] {
        var events: [GanCubeEvent] = []
        let msg = GanBitView(decryptedMessage)
        let eventType = msg.getBitWord(startBit: 0, bitLength: 8)
        let dataLength = msg.getBitWord(startBit: 8, bitLength: 8)

        switch eventType {
        case 0x01: // MOVE
            if lastSerial != -1 {
                lastLocalTimestampMs = timestampMs
                let cubeTs = Int64(msg.getBitWord(startBit: 16, bitLength: 32, littleEndian: true))
                let curSerial = msg.getBitWord(startBit: 48, bitLength: 16, littleEndian: true)
                serial = curSerial

                let direction = msg.getBitWord(startBit: 64, bitLength: 2)
                let faceBits = msg.getBitWord(startBit: 66, bitLength: 6)
                let faceMap = [2, 32, 8, 1, 16, 4]
                if let face = faceMap.firstIndex(of: faceBits), direction <= 1 {
                    let moveStr = GanProtocolUtils.moveNotation(face: face, direction: direction)
                    moveBuffer.append(GanCubeMovePayload(
                        face: face,
                        direction: direction,
                        move: moveStr,
                        serial: curSerial & 0xFF,
                        localTimestampMs: timestampMs,
                        cubeTimestampMs: cubeTs,
                        timestampMs: timestampMs
                    ))
                }
                events.append(contentsOf: evictMoveBuffer(transport: transport))
            }

        case 0xD1: // MOVE_HISTORY
            let startSerial = msg.getBitWord(startBit: 16, bitLength: 8)
            let count = max(0, (dataLength - 1) * 2)
            let histFaceMap = [1, 5, 3, 0, 4, 2]
            for i in 0..<count {
                guard 28 + 4 * i <= msg.totalBits else { break }
                let faceBits = msg.getBitWord(startBit: 24 + 4 * i, bitLength: 3)
                let direction = msg.getBitWord(startBit: 27 + 4 * i, bitLength: 1)
                if let face = histFaceMap.firstIndex(of: faceBits) {
                    let moveStr = GanProtocolUtils.moveNotation(face: face, direction: direction)
                    injectMissedMoveToBuffer(GanCubeMovePayload(
                        face: face,
                        direction: direction,
                        move: moveStr,
                        serial: (startSerial - i) & 0xFF,
                        localTimestampMs: nil,
                        cubeTimestampMs: nil,
                        timestampMs: timestampMs
                    ))
                }
            }
            events.append(contentsOf: evictMoveBuffer(transport: nil))

        case 0xED: // FACELETS
            let curSerial = msg.getBitWord(startBit: 16, bitLength: 16, littleEndian: true)
            serial = curSerial

            if lastSerial != -1 {
                if let lastLocal = lastLocalTimestampMs, (timestampMs - lastLocal) > 500 {
                    checkIfMoveMissed(transport: transport)
                }
            } else {
                lastSerial = curSerial & 0xFF
            }

            var cp: [Int] = []
            var co: [Int] = []
            var ep: [Int] = []
            var eo: [Int] = []

            for i in 0..<7 {
                cp.append(msg.getBitWord(startBit: 32 + i * 3, bitLength: 3))
                co.append(msg.getBitWord(startBit: 53 + i * 2, bitLength: 2))
            }
            cp.append(28 - cp.reduce(0, +))
            co.append((3 - (co.reduce(0, +) % 3)) % 3)

            for i in 0..<11 {
                ep.append(msg.getBitWord(startBit: 69 + i * 4, bitLength: 4))
                eo.append(msg.getBitWord(startBit: 113 + i, bitLength: 1))
            }
            ep.append(66 - ep.reduce(0, +))
            eo.append((2 - (eo.reduce(0, +) % 2)) % 2)

            if let facelets = GanProtocolUtils.toKociembaFacelets(cp: cp, co: co, ep: ep, eo: eo) {
                events.append(.facelets(GanCubeFaceletsPayload(
                    serial: curSerial & 0xFF,
                    facelets: facelets,
                    state: GanCubeStateArrays(cp: cp, co: co, ep: ep, eo: eo),
                    timestampMs: timestampMs
                )))
            }

        case 0xFA...0xFE: // HARDWARE INFO
            switch eventType {
            case 0xFA:
                let year = msg.getBitWord(startBit: 24, bitLength: 16, littleEndian: true)
                let month = msg.getBitWord(startBit: 40, bitLength: 8)
                let day = msg.getBitWord(startBit: 48, bitLength: 8)
                hwInfo[eventType] = String(format: "%04d-%02d-%02d", year, month, day)
            case 0xFC:
                let charCount = max(0, min(dataLength - 1, (msg.totalBits - 24) / 8))
                var bytes: [UInt8] = []
                for i in 0..<charCount {
                    let b = UInt8(msg.getBitWord(startBit: 24 + i * 8, bitLength: 8))
                    if b != 0 { bytes.append(b) }
                }
                hwInfo[eventType] = String(bytes: bytes, encoding: .utf8) ?? "GAN"
            case 0xFD:
                let swMajor = msg.getBitWord(startBit: 24, bitLength: 4)
                let swMinor = msg.getBitWord(startBit: 28, bitLength: 4)
                hwInfo[eventType] = "\(swMajor).\(swMinor)"
            case 0xFE:
                let hwMajor = msg.getBitWord(startBit: 24, bitLength: 4)
                let hwMinor = msg.getBitWord(startBit: 28, bitLength: 4)
                hwInfo[eventType] = "\(hwMajor).\(hwMinor)"
            default:
                break
            }

            if hwInfo.count == 4 {
                hardwareInfoEmitted = true
                events.append(buildHardwareEvent(timestampMs: timestampMs))
            }

        case 0xEC: // GYRO
            let firstGyro = !gyroObserved
            gyroObserved = true

            let qw = msg.getBitWord(startBit: 16, bitLength: 16)
            let qx = msg.getBitWord(startBit: 32, bitLength: 16)
            let qy = msg.getBitWord(startBit: 48, bitLength: 16)
            let qz = msg.getBitWord(startBit: 64, bitLength: 16)

            let vx = msg.getBitWord(startBit: 80, bitLength: 4)
            let vy = msg.getBitWord(startBit: 84, bitLength: 4)
            let vz = msg.getBitWord(startBit: 88, bitLength: 4)

            events.append(.gyro(GanCubeGyroPayload(
                quaternion: GanQuaternion(
                    x: GanProtocolUtils.decodeSignedMag16(qx),
                    y: GanProtocolUtils.decodeSignedMag16(qy),
                    z: GanProtocolUtils.decodeSignedMag16(qz),
                    w: GanProtocolUtils.decodeSignedMag16(qw)
                ),
                velocity: GanAngularVelocity(
                    x: GanProtocolUtils.decodeSignedMag4(vx),
                    y: GanProtocolUtils.decodeSignedMag4(vy),
                    z: GanProtocolUtils.decodeSignedMag4(vz)
                ),
                timestampMs: timestampMs
            )))

            if firstGyro && hardwareInfoEmitted && hwInfo.count == 4 {
                events.append(buildHardwareEvent(timestampMs: timestampMs))
            }

        case 0xEF: // BATTERY
            let bitPos = 8 + dataLength * 8
            if bitPos + 8 <= msg.totalBits {
                let level = min(msg.getBitWord(startBit: bitPos, bitLength: 8), 100)
                events.append(.battery(level: level, timestampMs: timestampMs))
            }

        case 0xEA: // DISCONNECT
            events.append(.disconnect(timestampMs: timestampMs))
            transport?.requestDisconnect()

        default:
            break
        }

        return events
    }
}

// MARK: - GAN Gen3 Protocol Driver (GAN356 i Carry 2, etc.)

public final class GanGen3ProtocolDriver: GanProtocolDriver {
    public let generation: GanProtocolGeneration = .gen3

    private var serial: Int = -1
    private var lastSerial: Int = -1
    private var lastLocalTimestampMs: Int64?
    private var lastHistoryRequestMs: Int64 = 0
    private var moveBuffer: [GanCubeMovePayload] = []

    public init() {}

    public func createCommandMessage(_ command: GanCubeCommand) -> [UInt8]? {
        var msg = [UInt8](repeating: 0, count: 16)
        switch command {
        case .requestFacelets:
            msg.replaceSubrange(0..<2, with: [0x68, 0x01])
        case .requestHardware:
            msg.replaceSubrange(0..<2, with: [0x68, 0x04])
        case .requestBattery:
            msg.replaceSubrange(0..<2, with: [0x68, 0x07])
        case .requestReset:
            msg = [0x68, 0x05, 0x05, 0x39, 0x77, 0x00, 0x00, 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0x00, 0x00, 0x00]
        }
        return msg
    }

    private func requestMoveHistory(transport: GanRawTransport?, serial: Int, count: Int) {
        guard let transport else { return }
        let now = GanProtocolUtils.nowMs()
        guard now - lastHistoryRequestMs >= 300 else { return }
        lastHistoryRequestMs = now

        var adjSerial = serial & 0xFF
        var adjCount = count
        if adjSerial % 2 == 0 { adjSerial = (adjSerial - 1) & 0xFF }
        if adjCount % 2 == 1 { adjCount += 1 }
        adjCount = min(adjCount, adjSerial + 1)
        guard adjCount > 0 else { return }

        var msg = [UInt8](repeating: 0, count: 16)
        msg.replaceSubrange(0..<6, with: [0x68, 0x03, UInt8(adjSerial), 0, UInt8(adjCount), 0])
        transport.sendRawCommand(msg)
    }

    private func evictMoveBuffer(transport: GanRawTransport?) -> [GanCubeEvent] {
        var evicted: [GanCubeEvent] = []
        while let head = moveBuffer.first {
            let diff = lastSerial == -1 ? 1 : ((head.serial - lastSerial) & 0xFF)
            if diff > 1 {
                if let transport {
                    requestMoveHistory(transport: transport, serial: head.serial, count: diff)
                }
                break
            } else {
                moveBuffer.removeFirst()
                evicted.append(.move(head))
                lastSerial = head.serial
            }
        }
        if moveBuffer.count > 12 {
            if let newest = moveBuffer.last {
                lastSerial = newest.serial
            }
            moveBuffer.removeAll()
            if let transport, let syncMsg = createCommandMessage(.requestFacelets) {
                transport.sendRawCommand(syncMsg)
            }
        }
        return evicted
    }

    private func isSerialInRange(start: Int, end: Int, serial: Int, closedStart: Bool = false, closedEnd: Bool = false) -> Bool {
        return ((end - start) & 0xFF) >= ((serial - start) & 0xFF)
            && (closedStart || ((start - serial) & 0xFF) > 0)
            && (closedEnd || ((end - serial) & 0xFF) > 0)
    }

    private func injectMissedMoveToBuffer(_ move: GanCubeMovePayload) {
        if let head = moveBuffer.first {
            if moveBuffer.contains(where: { $0.serial == move.serial }) { return }
            if !isSerialInRange(start: lastSerial, end: head.serial, serial: move.serial) { return }
            if move.serial == ((head.serial - 1) & 0xFF) {
                moveBuffer.insert(move, at: 0)
            }
        } else {
            if isSerialInRange(start: lastSerial, end: serial, serial: move.serial, closedStart: false, closedEnd: true) {
                moveBuffer.insert(move, at: 0)
            }
        }
    }

    public func handleStateEvent(transport: GanRawTransport?, decryptedMessage: [UInt8], timestampMs: Int64) -> [GanCubeEvent] {
        var events: [GanCubeEvent] = []
        let msg = GanBitView(decryptedMessage)
        let magic = msg.getBitWord(startBit: 0, bitLength: 8)
        let eventType = msg.getBitWord(startBit: 8, bitLength: 8)
        let dataLength = msg.getBitWord(startBit: 16, bitLength: 8)

        guard magic == 0x55 && dataLength > 0 else { return events }

        switch eventType {
        case 0x01: // MOVE
            if lastSerial != -1 {
                lastLocalTimestampMs = timestampMs
                let cubeTs = Int64(msg.getBitWord(startBit: 24, bitLength: 32, littleEndian: true))
                let curSerial = msg.getBitWord(startBit: 56, bitLength: 16, littleEndian: true)
                serial = curSerial
                let direction = msg.getBitWord(startBit: 72, bitLength: 2)
                let faceBits = msg.getBitWord(startBit: 74, bitLength: 6)
                if let face = [2, 32, 8, 1, 16, 4].firstIndex(of: faceBits), direction <= 1 {
                    moveBuffer.append(GanCubeMovePayload(
                        face: face,
                        direction: direction,
                        move: GanProtocolUtils.moveNotation(face: face, direction: direction),
                        serial: curSerial & 0xFF,
                        localTimestampMs: timestampMs,
                        cubeTimestampMs: cubeTs,
                        timestampMs: timestampMs
                    ))
                }
                events.append(contentsOf: evictMoveBuffer(transport: transport))
            }

        case 0x06: // MOVE_HISTORY
            let startSerial = msg.getBitWord(startBit: 24, bitLength: 8)
            let count = max(0, (dataLength - 1) * 2)
            for i in 0..<count {
                guard 36 + 4 * i <= msg.totalBits else { break }
                let faceBits = msg.getBitWord(startBit: 32 + 4 * i, bitLength: 3)
                let direction = msg.getBitWord(startBit: 35 + 4 * i, bitLength: 1)
                if let face = [1, 5, 3, 0, 4, 2].firstIndex(of: faceBits) {
                    injectMissedMoveToBuffer(GanCubeMovePayload(
                        face: face,
                        direction: direction,
                        move: GanProtocolUtils.moveNotation(face: face, direction: direction),
                        serial: (startSerial - i) & 0xFF,
                        localTimestampMs: nil,
                        cubeTimestampMs: nil,
                        timestampMs: timestampMs
                    ))
                }
            }
            events.append(contentsOf: evictMoveBuffer(transport: nil))

        case 0x02: // FACELETS
            let curSerial = msg.getBitWord(startBit: 24, bitLength: 16, littleEndian: true)
            serial = curSerial
            if lastSerial != -1 {
                if let lastLocal = lastLocalTimestampMs, (timestampMs - lastLocal) > 500 {
                    let diff = (serial - lastSerial) & 0xFF
                    if diff > 0 && (serial & 0xFF) != 0 {
                        let startSerial = moveBuffer.first?.serial ?? ((serial + 1) & 0xFF)
                        requestMoveHistory(transport: transport, serial: startSerial, count: diff + 1)
                    }
                }
            } else {
                lastSerial = curSerial & 0xFF
            }

            var cp: [Int] = [], co: [Int] = [], ep: [Int] = [], eo: [Int] = []
            for i in 0..<7 {
                cp.append(msg.getBitWord(startBit: 40 + i * 3, bitLength: 3))
                co.append(msg.getBitWord(startBit: 61 + i * 2, bitLength: 2))
            }
            cp.append(28 - cp.reduce(0, +))
            co.append((3 - (co.reduce(0, +) % 3)) % 3)

            for i in 0..<11 {
                ep.append(msg.getBitWord(startBit: 77 + i * 4, bitLength: 4))
                eo.append(msg.getBitWord(startBit: 121 + i, bitLength: 1))
            }
            ep.append(66 - ep.reduce(0, +))
            eo.append((2 - (eo.reduce(0, +) % 2)) % 2)

            if let facelets = GanProtocolUtils.toKociembaFacelets(cp: cp, co: co, ep: ep, eo: eo) {
                events.append(.facelets(GanCubeFaceletsPayload(
                    serial: curSerial & 0xFF,
                    facelets: facelets,
                    state: GanCubeStateArrays(cp: cp, co: co, ep: ep, eo: eo),
                    timestampMs: timestampMs
                )))
            }

        case 0x07: // HARDWARE
            let swMajor = msg.getBitWord(startBit: 72, bitLength: 4)
            let swMinor = msg.getBitWord(startBit: 76, bitLength: 4)
            let hwMajor = msg.getBitWord(startBit: 80, bitLength: 4)
            let hwMinor = msg.getBitWord(startBit: 84, bitLength: 4)
            var bytes: [UInt8] = []
            for i in 0..<5 {
                let b = UInt8(msg.getBitWord(startBit: 32 + i * 8, bitLength: 8))
                if b != 0 { bytes.append(b) }
            }
            let name = String(bytes: bytes, encoding: .utf8) ?? "GAN Gen3"
            events.append(.hardware(GanCubeHardwarePayload(
                hardwareName: name,
                hardwareVersion: "\(hwMajor).\(hwMinor)",
                softwareVersion: "\(swMajor).\(swMinor)",
                productDate: nil,
                gyroSupported: false,
                timestampMs: timestampMs
            )))

        case 0x10: // BATTERY
            let level = min(msg.getBitWord(startBit: 24, bitLength: 8), 100)
            events.append(.battery(level: level, timestampMs: timestampMs))

        case 0x11: // DISCONNECT
            events.append(.disconnect(timestampMs: timestampMs))
            transport?.requestDisconnect()

        default:
            break
        }

        return events
    }
}

// MARK: - GAN Gen2 Protocol Driver (GAN 12 ui, GAN 356 i3, i Carry, etc.)

public final class GanGen2ProtocolDriver: GanProtocolDriver {
    public let generation: GanProtocolGeneration = .gen2

    private var lastSerial: Int = -1
    private var lastMoveTimestampMs: Int64 = 0
    private var cubeTimestampMs: Int64 = 0

    public init() {}

    public func createCommandMessage(_ command: GanCubeCommand) -> [UInt8]? {
        var msg = [UInt8](repeating: 0, count: 20)
        switch command {
        case .requestFacelets:
            msg[0] = 0x04
        case .requestHardware:
            msg[0] = 0x05
        case .requestBattery:
            msg[0] = 0x09
        case .requestReset:
            let resetBytes: [UInt8] = [
                0x0A, 0x05, 0x39, 0x77, 0x00, 0x00, 0x01, 0x23,
                0x45, 0x67, 0x89, 0xAB, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
            ]
            msg = resetBytes
        }
        return msg
    }

    public func handleStateEvent(transport: GanRawTransport?, decryptedMessage: [UInt8], timestampMs: Int64) -> [GanCubeEvent] {
        var events: [GanCubeEvent] = []
        let msg = GanBitView(decryptedMessage)
        let eventType = msg.getBitWord(startBit: 0, bitLength: 4)

        switch eventType {
        case 0x01: // GYRO
            let qw = msg.getBitWord(startBit: 4, bitLength: 16)
            let qx = msg.getBitWord(startBit: 20, bitLength: 16)
            let qy = msg.getBitWord(startBit: 36, bitLength: 16)
            let qz = msg.getBitWord(startBit: 52, bitLength: 16)
            let vx = msg.getBitWord(startBit: 68, bitLength: 4)
            let vy = msg.getBitWord(startBit: 72, bitLength: 4)
            let vz = msg.getBitWord(startBit: 76, bitLength: 4)
            events.append(.gyro(GanCubeGyroPayload(
                quaternion: GanQuaternion(
                    x: GanProtocolUtils.decodeSignedMag16(qx),
                    y: GanProtocolUtils.decodeSignedMag16(qy),
                    z: GanProtocolUtils.decodeSignedMag16(qz),
                    w: GanProtocolUtils.decodeSignedMag16(qw)
                ),
                velocity: GanAngularVelocity(
                    x: GanProtocolUtils.decodeSignedMag4(vx),
                    y: GanProtocolUtils.decodeSignedMag4(vy),
                    z: GanProtocolUtils.decodeSignedMag4(vz)
                ),
                timestampMs: timestampMs
            )))

        case 0x02: // MOVE
            if lastSerial != -1 {
                let serial = msg.getBitWord(startBit: 4, bitLength: 8)
                let diff = min((serial - lastSerial) & 0xFF, 7)
                lastSerial = serial
                if diff > 0 {
                    for i in stride(from: diff - 1, through: 0, by: -1) {
                        let face = msg.getBitWord(startBit: 12 + 5 * i, bitLength: 4)
                        let direction = msg.getBitWord(startBit: 16 + 5 * i, bitLength: 1)
                        var elapsed = Int64(msg.getBitWord(startBit: 47 + 16 * i, bitLength: 16))
                        if elapsed == 0 {
                            elapsed = max(0, timestampMs - lastMoveTimestampMs)
                        }
                        cubeTimestampMs += elapsed
                        if face < 6 {
                            events.append(.move(GanCubeMovePayload(
                                face: face,
                                direction: direction,
                                move: GanProtocolUtils.moveNotation(face: face, direction: direction),
                                serial: (serial - i) & 0xFF,
                                localTimestampMs: i == 0 ? timestampMs : nil,
                                cubeTimestampMs: cubeTimestampMs,
                                timestampMs: timestampMs
                            )))
                        }
                    }
                    lastMoveTimestampMs = timestampMs
                }
            }

        case 0x04: // FACELETS
            let serial = msg.getBitWord(startBit: 4, bitLength: 8)
            if lastSerial == -1 { lastSerial = serial }
            var cp: [Int] = [], co: [Int] = [], ep: [Int] = [], eo: [Int] = []
            for i in 0..<7 {
                cp.append(msg.getBitWord(startBit: 12 + i * 3, bitLength: 3))
                co.append(msg.getBitWord(startBit: 33 + i * 2, bitLength: 2))
            }
            cp.append(28 - cp.reduce(0, +))
            co.append((3 - (co.reduce(0, +) % 3)) % 3)

            for i in 0..<11 {
                ep.append(msg.getBitWord(startBit: 47 + i * 4, bitLength: 4))
                eo.append(msg.getBitWord(startBit: 91 + i, bitLength: 1))
            }
            ep.append(66 - ep.reduce(0, +))
            eo.append((2 - (eo.reduce(0, +) % 2)) % 2)

            if let facelets = GanProtocolUtils.toKociembaFacelets(cp: cp, co: co, ep: ep, eo: eo) {
                events.append(.facelets(GanCubeFaceletsPayload(
                    serial: serial,
                    facelets: facelets,
                    state: GanCubeStateArrays(cp: cp, co: co, ep: ep, eo: eo),
                    timestampMs: timestampMs
                )))
            }

        case 0x05: // HARDWARE
            let hwMajor = msg.getBitWord(startBit: 8, bitLength: 8)
            let hwMinor = msg.getBitWord(startBit: 16, bitLength: 8)
            let swMajor = msg.getBitWord(startBit: 24, bitLength: 8)
            let swMinor = msg.getBitWord(startBit: 32, bitLength: 8)
            let gyroSupported = msg.getBitWord(startBit: 104, bitLength: 1) != 0
            var bytes: [UInt8] = []
            for i in 0..<8 {
                let b = UInt8(msg.getBitWord(startBit: 40 + i * 8, bitLength: 8))
                if b != 0 { bytes.append(b) }
            }
            let name = String(bytes: bytes, encoding: .utf8) ?? "GAN Gen2"
            events.append(.hardware(GanCubeHardwarePayload(
                hardwareName: name,
                hardwareVersion: "\(hwMajor).\(hwMinor)",
                softwareVersion: "\(swMajor).\(swMinor)",
                productDate: nil,
                gyroSupported: gyroSupported,
                timestampMs: timestampMs
            )))

        case 0x09: // BATTERY
            let level = min(msg.getBitWord(startBit: 8, bitLength: 8), 100)
            events.append(.battery(level: level, timestampMs: timestampMs))

        case 0x0D: // DISCONNECT
            events.append(.disconnect(timestampMs: timestampMs))
            transport?.requestDisconnect()

        default:
            break
        }

        return events
    }
}
