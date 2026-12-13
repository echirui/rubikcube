import Foundation

public enum CubeFace: Int, CaseIterable, Codable, Sendable, Hashable {
    case u = 0 // White (Up)
    case r = 1 // Red (Right)
    case f = 2 // Green (Front)
    case d = 3 // Yellow (Down)
    case l = 4 // Orange (Left)
    case b = 5 // Blue (Back)

    public var symbol: Character {
        switch self {
        case .u: return "U"
        case .r: return "R"
        case .f: return "F"
        case .d: return "D"
        case .l: return "L"
        case .b: return "B"
        }
    }

    public var opposite: CubeFace {
        switch self {
        case .u: return .d
        case .d: return .u
        case .r: return .l
        case .l: return .r
        case .f: return .b
        case .b: return .f
        }
    }

    public var axis: Int {
        switch self {
        case .u, .d: return 0
        case .r, .l: return 1
        case .f, .b: return 2
        }
    }

    public var japaneseColorName: String {
        switch self {
        case .u: return "白 (U)"
        case .r: return "赤 (R)"
        case .f: return "緑 (F)"
        case .d: return "黄 (D)"
        case .l: return "橙 (L)"
        case .b: return "青 (B)"
        }
    }

    public init?(symbol: Character) {
        switch symbol {
        case "U", "u": self = .u
        case "R", "r": self = .r
        case "F", "f": self = .f
        case "D", "d": self = .d
        case "L", "l": self = .l
        case "B", "b": self = .b
        default: return nil
        }
    }
}

public enum TurnAmount: Int, Codable, Sendable, Hashable {
    case cw = 1     // 90 deg CW
    case double = 2 // 180 deg
    case ccw = 3    // 90 deg CCW (270 deg CW)

    public var inverse: TurnAmount {
        switch self {
        case .cw: return .ccw
        case .ccw: return .cw
        case .double: return .double
        }
    }

    public var suffix: String {
        switch self {
        case .cw: return ""
        case .double: return "2"
        case .ccw: return "'"
        }
    }

    public var quarterTurns: Int {
        switch self {
        case .cw, .ccw: return 1
        case .double: return 2
        }
    }
}

public struct CubeMove: Codable, Sendable, Hashable, CustomStringConvertible {
    public let face: CubeFace
    public let amount: TurnAmount

    public init(face: CubeFace, amount: TurnAmount = .cw) {
        self.face = face
        self.amount = amount
    }

    public init?(notation: String) {
        let trimmed = notation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, let face = CubeFace(symbol: first) else { return nil }
        let rest = String(trimmed.dropFirst())
        switch rest {
        case "": self.amount = .cw
        case "'", "’": self.amount = .ccw
        case "2", "2'": self.amount = .double
        default: return nil
        }
        self.face = face
    }

    public var notation: String {
        "\(face.symbol)\(amount.suffix)"
    }

    public var description: String { notation }

    public var inverse: CubeMove {
        CubeMove(face: face, amount: amount.inverse)
    }

    /// Expands a double move (e.g. R2) into two quarter turns [R, R]; quarter turns stay as [self].
    public var quarterTurnExpansion: [CubeMove] {
        switch amount {
        case .cw, .ccw: return [self]
        case .double: return [CubeMove(face: face, amount: .cw), CubeMove(face: face, amount: .cw)]
        }
    }

    public static func parseSequence(_ text: String) -> [CubeMove] {
        text
            .replacingOccurrences(of: "(", with: " ")
            .replacingOccurrences(of: ")", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .compactMap { CubeMove(notation: String($0)) }
    }

    public static func formatSequence(_ moves: [CubeMove]) -> String {
        moves.map(\.notation).joined(separator: " ")
    }

    /// Returns the inverse sequence (reversed order, each move inverted).
    public static func invertSequence(_ moves: [CubeMove]) -> [CubeMove] {
        moves.reversed().map(\.inverse)
    }

    /// Combines consecutive same-face moves into HTM notation (e.g. R + R -> R2, R + R' -> cancelled).
    public static func simplify(_ moves: [CubeMove]) -> [CubeMove] {
        var stack: [CubeMove] = []
        for m in moves {
            if let last = stack.last, last.face == m.face {
                stack.removeLast()
                let combined = (last.amount.rawValue + m.amount.rawValue) % 4
                if let newAmount = TurnAmount(rawValue: combined) {
                    stack.append(CubeMove(face: m.face, amount: newAmount))
                }
            } else {
                stack.append(m)
            }
        }
        return stack
    }
}

/// A move recorded during a solve or drill with relative elapsed timestamp in milliseconds.
public struct TimestampedMove: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let move: CubeMove
    public let timestampMs: Int64

    public init(id: UUID = UUID(), move: CubeMove, timestampMs: Int64) {
        self.id = id
        self.move = move
        self.timestampMs = timestampMs
    }
}
