import Foundation

/// 54-facelet representation of a 3x3 Rubik's Cube in Kociemba order (U, R, F, D, L, B).
/// Indices: U=0..8, R=9..17, F=18..26, D=27..35, L=36..44, B=45..53.
public struct CubeState: Equatable, Hashable, Codable, Sendable {
    public var facelets: [CubeFace]

    public static let solved: CubeState = {
        var arr: [CubeFace] = []
        arr.reserveCapacity(54)
        for face in CubeFace.allCases {
            for _ in 0..<9 { arr.append(face) }
        }
        return CubeState(facelets: arr)
    }()

    public init(facelets: [CubeFace]) {
        if facelets.count == 54 {
            self.facelets = facelets
        } else {
            self.facelets = CubeState.solved.facelets
        }
    }

    public init?(kociembaString: String) {
        guard kociembaString.count == 54 else { return nil }
        var arr: [CubeFace] = []
        arr.reserveCapacity(54)
        for ch in kociembaString {
            guard let f = CubeFace(symbol: ch) else { return nil }
            arr.append(f)
        }
        self.facelets = arr
    }

    public var kociembaString: String {
        String(facelets.map(\.symbol))
    }

    public var isSolved: Bool {
        for fIdx in 0..<6 {
            let center = facelets[fIdx * 9 + 4]
            for i in 0..<9 {
                if facelets[fIdx * 9 + i] != center {
                    return false
                }
            }
        }
        return true
    }

    public func applying(_ move: CubeMove) -> CubeState {
        var copy = self
        copy.apply(move)
        return copy
    }

    public func applying(_ moves: [CubeMove]) -> CubeState {
        var copy = self
        for m in moves {
            copy.apply(m)
        }
        return copy
    }

    public mutating func apply(_ move: CubeMove) {
        for _ in 0..<move.amount.rawValue {
            applyCW(move.face)
        }
    }

    private mutating func applyCW(_ face: CubeFace) {
        let o = face.rawValue * 9
        cycle(o + 0, o + 2, o + 8, o + 6)
        cycle(o + 1, o + 5, o + 7, o + 3)

        switch face {
        case .u:
            cycle(18, 36, 45, 9)
            cycle(19, 37, 46, 10)
            cycle(20, 38, 47, 11)
        case .r:
            cycle(20, 2, 51, 29)
            cycle(23, 5, 48, 32)
            cycle(26, 8, 45, 35)
        case .f:
            cycle(6, 9, 29, 44)
            cycle(7, 12, 28, 41)
            cycle(8, 15, 27, 38)
        case .d:
            cycle(24, 15, 51, 42)
            cycle(25, 16, 52, 43)
            cycle(26, 17, 53, 44)
        case .l:
            cycle(0, 18, 27, 53)
            cycle(3, 21, 30, 50)
            cycle(6, 24, 33, 47)
        case .b:
            cycle(2, 36, 33, 17)
            cycle(1, 39, 34, 14)
            cycle(0, 42, 35, 11)
        }
    }

    private mutating func cycle(_ a: Int, _ b: Int, _ c: Int, _ d: Int) {
        let tmp = facelets[d]
        facelets[d] = facelets[c]
        facelets[c] = facelets[b]
        facelets[b] = facelets[a]
        facelets[a] = tmp
    }
}
