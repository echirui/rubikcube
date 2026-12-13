import Foundation
import CoreBluetooth

public enum GanProtocolGeneration: String, Codable, Sendable {
    case gen2 = "Gen2"
    case gen3 = "Gen3"
    case gen4 = "Gen4"
}

public enum GanDefinitions {
    // MARK: - GAN Gen2 Protocol UUIDs
    public static let gen2Service = CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DC4179")
    public static let gen2CommandCharacteristic = CBUUID(string: "28BE4A4A-CD67-11E9-A32F-2A2AE2DBCCE4")
    public static let gen2StateCharacteristic = CBUUID(string: "28BE4CB6-CD67-11E9-A32F-2A2AE2DBCCE4")

    // MARK: - GAN Gen3 Protocol UUIDs
    public static let gen3Service = CBUUID(string: "8653000A-43E6-47B7-9CB0-5FC21D4AE340")
    public static let gen3CommandCharacteristic = CBUUID(string: "8653000C-43E6-47B7-9CB0-5FC21D4AE340")
    public static let gen3StateCharacteristic = CBUUID(string: "8653000B-43E6-47B7-9CB0-5FC21D4AE340")

    // MARK: - GAN Gen4 Protocol UUIDs (GAN i4 Maglev, GAN 12 ui Maglev, GAN 14 ui FreePlay, etc.)
    public static let gen4Service = CBUUID(string: "00000010-0000-FFF7-FFF6-FFF5FFF4FFF0")
    public static let gen4CommandCharacteristic = CBUUID(string: "0000FFF5-0000-1000-8000-00805F9B34FB")
    public static let gen4StateCharacteristic = CBUUID(string: "0000FFF6-0000-1000-8000-00805F9B34FB")

    public static let allServiceUUIDs: [CBUUID] = [gen4Service, gen3Service, gen2Service]

    public static let namePrefixes = ["GAN", "MG", "AiCube"]

    // MARK: - Encryption Keys
    /// Standard key/IV used by GAN Gen2, Gen3, and Gen4 cubes
    public static let ganKey: [UInt8] = [
        0x01, 0x02, 0x42, 0x28, 0x31, 0x91, 0x16, 0x07,
        0x20, 0x05, 0x18, 0x54, 0x42, 0x11, 0x12, 0x53
    ]
    public static let ganIV: [UInt8] = [
        0x11, 0x03, 0x32, 0x28, 0x21, 0x01, 0x76, 0x27,
        0x20, 0x95, 0x78, 0x14, 0x32, 0x12, 0x02, 0x43
    ]

    /// Key/IV used by MoYu AI 2023 cubes
    public static let moyuKey: [UInt8] = [
        0x05, 0x12, 0x02, 0x45, 0x02, 0x01, 0x29, 0x56,
        0x12, 0x78, 0x12, 0x76, 0x81, 0x01, 0x08, 0x03
    ]
    public static let moyuIV: [UInt8] = [
        0x01, 0x44, 0x28, 0x06, 0x86, 0x21, 0x22, 0x28,
        0x51, 0x05, 0x08, 0x31, 0x82, 0x02, 0x21, 0x06
    ]
}
