import Foundation
import CommonCrypto

public enum GanCryptoError: Error, LocalizedError {
    case invalidKeyLength
    case invalidIVLength
    case invalidSaltLength
    case invalidMACAddress(String)
    case payloadTooShort(Int)
    case cryptorFailed(CCCryptorStatus)

    public var errorDescription: String? {
        switch self {
        case .invalidKeyLength: return "AESキーは16バイトである必要があります。"
        case .invalidIVLength: return "AES IVは16バイトである必要があります。"
        case .invalidSaltLength: return "ソルトは6バイトである必要があります。"
        case .invalidMACAddress(let mac): return "MACアドレスの形式が不正です: \(mac)"
        case .payloadTooShort(let len): return "暗号化対象データが16バイト未満です (\(len) bytes)。"
        case .cryptorFailed(let status): return "AES暗号処理エラー (CCCryptorStatus: \(status))"
        }
    }
}

/// AES-128-CBC chunk encrypter used by GAN Gen2, Gen3, and Gen4 Smart Cubes.
public final class GanCubeEncrypter: Sendable {
    private let key: [UInt8]
    private let iv: [UInt8]

    /// Creates an encrypter using the base 16-byte key, 16-byte IV, and 6-byte salt (reversed MAC bytes).
    public init(baseKey: [UInt8], baseIV: [UInt8], salt: [UInt8]) throws {
        guard baseKey.count == 16 else { throw GanCryptoError.invalidKeyLength }
        guard baseIV.count == 16 else { throw GanCryptoError.invalidIVLength }
        guard salt.count == 6 else { throw GanCryptoError.invalidSaltLength }

        var saltedKey = baseKey
        var saltedIV = baseIV
        for i in 0..<6 {
            // Exact GAN protocol specification uses modulo 0xFF (255), NOT 0x100 (256)
            saltedKey[i] = UInt8((Int(baseKey[i]) + Int(salt[i])) % 0xFF)
            saltedIV[i] = UInt8((Int(baseIV[i]) + Int(salt[i])) % 0xFF)
        }
        self.key = saltedKey
        self.iv = saltedIV
    }

    /// Convenience initializer from standard colon-separated MAC address string (e.g., "AA:BB:CC:DD:EE:FF").
    public convenience init(macAddress: String, isMoYuAI: Bool = false) throws {
        let salt = try Self.salt(fromMACAddress: macAddress)
        let baseKey = isMoYuAI ? GanDefinitions.moyuKey : GanDefinitions.ganKey
        let baseIV = isMoYuAI ? GanDefinitions.moyuIV : GanDefinitions.ganIV
        try self.init(baseKey: baseKey, baseIV: baseIV, salt: salt)
    }

    /// Parses MAC address string ("AA:BB:CC:DD:EE:FF") and returns reversed 6-byte salt.
    public static func salt(fromMACAddress macAddress: String) throws -> [UInt8] {
        let parts = macAddress
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0 == ":" || $0 == "-" || $0 == " " })
        guard parts.count == 6 else {
            throw GanCryptoError.invalidMACAddress(macAddress)
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(6)
        for part in parts {
            guard part.count == 2, let byte = UInt8(part, radix: 16) else {
                throw GanCryptoError.invalidMACAddress(macAddress)
            }
            bytes.append(byte)
        }
        return Array(bytes.reversed())
    }

    /// Extracts MAC address from CoreBluetooth's CBAdvertisementDataManufacturerDataKey raw Data.
    /// Raw data begins with 2-byte little-endian Company Identifier Code (for GAN, low byte is 0x01),
    /// followed by manufacturer payload. Taking the first 9 payload bytes (raw bytes 2..<11) and
    /// reversing its last 6 bytes yields the MAC address.
    public static func extractMAC(fromManufacturerData data: Data) -> String? {
        guard data.count >= 8 else { return nil }
        // In CoreBluetooth, bytes 0..1 are the little-endian Company Identifier Code (CIC).
        // GAN CICs have the form (i << 8) | 0x01, so byte 0 is 0x01.
        // We check payload bytes 2..<min(data.count, 11) (matches gan-web-bluetooth slice(2, 11)).
        let payloadStart = 2
        let payloadEnd = min(data.count, 11)
        let payload = Array(data[payloadStart..<payloadEnd])
        guard payload.count >= 6 else { return nil }

        var macParts: [String] = []
        macParts.reserveCapacity(6)
        for i in 1...6 {
            let byte = payload[payload.count - i]
            macParts.append(String(format: "%02X", byte))
        }
        return macParts.joined(separator: ":")
    }

    /// Checks if CoreBluetooth manufacturer data has a GAN Company Identifier Code ((i << 8) | 0x01).
    public static func isGanManufacturerData(_ data: Data) -> Bool {
        guard data.count >= 8 else { return false }
        return data[0] == 0x01
    }

    public func encrypt(_ data: [UInt8]) throws -> [UInt8] {
        guard data.count >= 16 else { throw GanCryptoError.payloadTooShort(data.count) }
        var result = data
        try cryptChunk(&result, offset: 0, operation: CCOperation(kCCEncrypt))
        if result.count > 16 {
            try cryptChunk(&result, offset: result.count - 16, operation: CCOperation(kCCEncrypt))
        }
        return result
    }

    public func decrypt(_ data: [UInt8]) throws -> [UInt8] {
        guard data.count >= 16 else { throw GanCryptoError.payloadTooShort(data.count) }
        var result = data
        if result.count > 16 {
            try cryptChunk(&result, offset: result.count - 16, operation: CCOperation(kCCDecrypt))
        }
        try cryptChunk(&result, offset: 0, operation: CCOperation(kCCDecrypt))
        return result
    }

    private func cryptChunk(_ buffer: inout [UInt8], offset: Int, operation: CCOperation) throws {
        let chunk = Array(buffer[offset..<(offset + 16)])
        var outBytes = [UInt8](repeating: 0, count: 16)
        var numBytesProcessed: size_t = 0

        let status = CCCrypt(
            operation,
            CCAlgorithm(kCCAlgorithmAES),
            CCOptions(0), // CBC mode, no padding (exact 16-byte block)
            key,
            kCCKeySizeAES128,
            iv,
            chunk,
            16,
            &outBytes,
            16,
            &numBytesProcessed
        )

        guard status == kCCSuccess, numBytesProcessed == 16 else {
            throw GanCryptoError.cryptorFailed(status)
        }
        buffer.replaceSubrange(offset..<(offset + 16), with: outBytes)
    }
}
