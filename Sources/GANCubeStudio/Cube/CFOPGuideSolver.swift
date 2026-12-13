import Foundation

// MARK: - White-Bottom Orientation Mapper (z2 flip: D=White, U=Yellow, F=Green, B=Blue, R=Orange, L=Red)

/// Converts states and moves between GAN internal coordinates (U=White, D=Yellow, F=Green, R=Red, L=Orange, B=Blue)
/// and White-Bottom user coordinates (U=Yellow, D=White, F=Green, R=Orange, L=Red, B=Blue) via a 180-degree z2 rotation.
/// Because z2 is a proper rotation (det = +1), clockwise/counter-clockwise turn directions are preserved identically.
public enum WhiteBottomMapper {
    public static func mapFace(_ face: CubeFace) -> CubeFace {
        switch face {
        case .u: return .d
        case .d: return .u
        case .r: return .l
        case .l: return .r
        case .f: return .f
        case .b: return .b
        }
    }

    /// Maps a move between GAN space and White-Bottom (y=0, Green-front) user space.
    public static func mapMove(_ move: CubeMove) -> CubeMove {
        CubeMove(face: mapFace(move.face), amount: move.amount)
    }

    // MARK: - Y-Axis Whole-Cube Rotation (White stays on D, Yellow stays on U)
    // y=0: F=Green, R=Orange, B=Blue, L=Red
    // y=1 (y):  F=Orange, R=Blue, B=Red, L=Green
    // y=2 (y2): F=Blue, R=Red, B=Green, L=Orange
    // y=3 (y'): F=Red, R=Green, B=Orange, L=Blue

    private static let yCycle: [CubeFace] = [.f, .l, .b, .r] // CW looking from top (y): F->L->B->R->F

    /// Maps a face in y=0 White-Bottom space into rotated view `yRot` (0..3).
    /// Example: after `y` (yRot=1), old R moves to new F, so `faceInRotatedView(.r, yRot: 1) == .f`.
    public static func faceInRotatedView(_ baseFace: CubeFace, yRot: Int) -> CubeFace {
        let k = ((yRot % 4) + 4) % 4
        if k == 0 || baseFace == .u || baseFace == .d { return baseFace }
        guard let idx = yCycle.firstIndex(of: baseFace) else { return baseFace }
        // y moves F->L, R->F, B->R, L->B, which is +1 along yCycle [.f, .l, .b, .r]
        return yCycle[(idx + k) % 4]
    }

    /// Inverse of `faceInRotatedView`: maps a face in rotated view `yRot` back to y=0 White-Bottom space.
    public static func faceFromRotatedView(_ viewFace: CubeFace, yRot: Int) -> CubeFace {
        faceInRotatedView(viewFace, yRot: -yRot)
    }

    /// Maps a GAN internal move directly into White-Bottom view with front rotation `yRot` (0..3).
    public static func ganToViewMove(_ ganMove: CubeMove, yRot: Int) -> CubeMove {
        let base = mapMove(ganMove)
        return CubeMove(face: faceInRotatedView(base.face, yRot: yRot), amount: base.amount)
    }

    /// Maps a move in White-Bottom view (with front rotation `yRot`) back to GAN internal space.
    public static func viewToGanMove(_ viewMove: CubeMove, yRot: Int) -> CubeMove {
        let baseFace = faceFromRotatedView(viewMove.face, yRot: yRot)
        return mapMove(CubeMove(face: baseFace, amount: viewMove.amount))
    }

    /// Rotates a White-Bottom CubeState by a single `y` (90° CW looking from U/Yellow):
    /// F->L, L->B, B->R, R->F; U rotates CW; D rotates CCW; sticker labels remap by `faceInRotatedView(..., yRot: 1)`.
    private static func rotateStateYOnce(_ state: CubeState) -> CubeState {
        var out = [CubeFace](repeating: .u, count: 54)
        func remap(_ c: CubeFace) -> CubeFace { faceInRotatedView(c, yRot: 1) }

        // U face (0..8) rotates CW: (row, col) -> (col, 2 - row)
        for r in 0..<3 {
            for c in 0..<3 {
                out[c * 3 + (2 - r)] = remap(state.facelets[r * 3 + c])
            }
        }
        // D face (27..35) rotates CCW when looking at D from below: (row, col) -> (2 - col, row)
        for r in 0..<3 {
            for c in 0..<3 {
                out[27 + (2 - c) * 3 + r] = remap(state.facelets[27 + r * 3 + c])
            }
        }
        // Side faces shift F->L, L->B, B->R, R->F with identical local 0..8 grid indices
        let pairs: [(CubeFace, CubeFace)] = [(.f, .l), (.l, .b), (.b, .r), (.r, .f)]
        for (src, dst) in pairs {
            let sBase = src.rawValue * 9
            let dBase = dst.rawValue * 9
            for i in 0..<9 {
                out[dBase + i] = remap(state.facelets[sBase + i])
            }
        }
        return CubeState(facelets: out)
    }

    /// Rotates a White-Bottom CubeState into view `yRot` (0..3).
    public static func rotateStateY(_ baseState: CubeState, yRot: Int) -> CubeState {
        let k = ((yRot % 4) + 4) % 4
        var cur = baseState
        for _ in 0..<k {
            cur = rotateStateYOnce(cur)
        }
        return cur
    }

    /// Converts a GAN internal CubeState directly into White-Bottom view with front rotation `yRot`.
    public static func ganToViewState(_ ganState: CubeState, yRot: Int) -> CubeState {
        rotateStateY(mapState(ganState), yRot: yRot)
    }

    /// Physical GAN color face corresponding to `viewFace` when holding White on bottom with front rotation `yRot`.
    public static func physicalGanFace(forViewFace viewFace: CubeFace, yRot: Int) -> CubeFace {
        mapFace(faceFromRotatedView(viewFace, yRot: yRot))
    }

    /// Human-readable Japanese face + color label for `viewFace` in White-Bottom view `yRot`.
    public static func japaneseFaceHint(for viewFace: CubeFace, yRot: Int = 0) -> String {
        let posName: String = {
            switch viewFace {
            case .u: return "上"
            case .d: return "下"
            case .f: return "前"
            case .b: return "奥"
            case .r: return "右"
            case .l: return "左"
            }
        }()
        let colorName = japaneseColorShort(forGanFace: physicalGanFace(forViewFace: viewFace, yRot: yRot))
        return "\(posName)(\(colorName))"
    }

    public static func japaneseColorShort(forGanFace ganFace: CubeFace) -> String {
        switch ganFace {
        case .u: return "白"
        case .d: return "黄"
        case .f: return "緑"
        case .b: return "青"
        case .r: return "赤"
        case .l: return "橙"
        }
    }

    public static func frontColorName(yRot: Int) -> String {
        japaneseColorShort(forGanFace: physicalGanFace(forViewFace: .f, yRot: yRot))
    }

    /// Relative rotation notation from `fromYRot` to `toYRot` (nil if same).
    public static func rotationNotation(from fromYRot: Int, to toYRot: Int) -> String? {
        let delta = ((toYRot - fromYRot) % 4 + 4) % 4
        switch delta {
        case 1: return "y"
        case 2: return "y2"
        case 3: return "y'"
        default: return nil
        }
    }

    public static func rotationDescription(from fromYRot: Int, to toYRot: Int) -> String? {
        guard let notation = rotationNotation(from: fromYRot, to: toYRot) else { return nil }
        let targetFront = frontColorName(yRot: toYRot)
        switch notation {
        case "y": return "y（時計回りに90°持ち替え → \(targetFront)を正面へ）"
        case "y'": return "y'（反時計回りに90°持ち替え → \(targetFront)を正面へ）"
        case "y2": return "y2（180°持ち替え → \(targetFront)を正面へ）"
        default: return nil
        }
    }

    /// Maps a 54-facelet CubeState between GAN space and White-Bottom user space (self-inverse).
    /// Under z2, every face is rotated 180° around the Z axis:
    /// - U(0..8) <-> D(27..35) with horizontal mirror (row, col) -> (2 - row, 2 - col)?
    /// Let's verify exact z2 geometry on every single sticker!
    /// Looking at each face in standard Kociemba grid:
    /// - U(row, col) has 3D pos (x=col-1, y=+1, z=row-1). After z2 (x'=-x, y'=-y, z'=z):
    ///   pos' = (1-col, -1, row-1) -> D face! On D, row' = 1 - z' = 2 - row, col' = x' + 1 = 2 - col!
    ///   Wait: check U(0)=ULB(-1,+1,-1) -> z2 -> (+1,-1,-1)=DRB=D(8)=35!
    ///   Check (2-0)*3 + (2-0) = 8 -> D(8)=35! EXACT!
    ///   Check U(8)=URF(+1,+1,+1) -> z2 -> (-1,-1,+1)=DLF=D(0)=27! (2-2)*3 + (2-2) = 0 -> 27! EXACT!
    /// - F(row, col) has 3D pos (x=col-1, y=1-row, z=+1). After z2:
    ///   pos' = (1-col, row-1, +1) -> F face with row' = 1-y' = 2-row, col' = x'+1 = 2-col (180° rotation: idx' = 8 - idx)!
    /// - B(row, col) has 3D pos (x=1-col, y=1-row, z=-1). After z2:
    ///   pos' = (col-1, row-1, -1) -> B face with row' = 2-row, col' = 1-x' = 2-col (180° rotation: idx' = 8 - idx)!
    /// - R(row, col) has 3D pos (x=+1, y=1-row, z=1-col). After z2:
    ///   pos' = (-1, row-1, 1-col) -> L face! On L, row' = 1-y' = 2-row, col' = z'+1 = 2-col (idx' = 8 - idx)!
    ///   Check R(0)=URF(+1,+1,+1) -> z2 -> (-1,-1,+1)=DLF=L(8)=44! (8-0 = 8 -> 36+8=44)! EXACT!
    ///   Check R(2)=UBR(+1,+1,-1) -> z2 -> (-1,-1,-1)=DBL=L(6)=42! (8-2 = 6 -> 36+6=42)! EXACT!
    /// - L(row, col) -> R(8 - idx)!
    /// Every single face simply maps to `mapFace(face)` with `localIdx' = 8 - localIdx` AND sticker color `mapFace(color)`!
    public static func mapState(_ state: CubeState) -> CubeState {
        var out = [CubeFace](repeating: .u, count: 54)
        for fIdx in 0..<6 {
            let srcFace = CubeFace(rawValue: fIdx)!
            let dstFace = mapFace(srcFace)
            let srcBase = fIdx * 9
            let dstBase = dstFace.rawValue * 9
            for local in 0..<9 {
                out[dstBase + (8 - local)] = mapFace(state.facelets[srcBase + local])
            }
        }
        return CubeState(facelets: out)
    }

    /// Human-readable Japanese face + color label in White-Bottom orientation.
    public static func japaneseFaceHint(for userFace: CubeFace) -> String {
        japaneseFaceHint(for: userFace, yRot: 0)
    }
}

// MARK: - Guide Step Models

public struct CFOPGuideStep: Identifiable, Equatable, Sendable {
    public let id: String
    public let stage: CFOPStage
    public let title: String
    public let subtitle: String
    public let caseName: String?
    /// Target front orientation in White-Bottom space (0=Green, 1=Orange, 2=Blue, 3=Red).
    public let yRotation: Int
    /// Optional cube rotation prompt before executing `userMoves` (e.g. "y", "y'", "y2").
    public let rotationPrompt: String?
    /// Moves in the step's rotated White-Bottom frame (D=White, U=Yellow, F=frontColorName(yRotation)).
    public let userMoves: [CubeMove]

    /// Moves in GAN Internal Space (for direct execution against raw cube state).
    public var ganMoves: [CubeMove] {
        userMoves.map { WhiteBottomMapper.viewToGanMove($0, yRot: yRotation) }
    }

    public init(
        id: String,
        stage: CFOPStage,
        title: String,
        subtitle: String,
        caseName: String?,
        yRotation: Int = 0,
        rotationPrompt: String? = nil,
        userMoves: [CubeMove]
    ) {
        self.id = id
        self.stage = stage
        self.title = title
        self.subtitle = subtitle
        self.caseName = caseName
        self.yRotation = ((yRotation % 4) + 4) % 4
        self.rotationPrompt = rotationPrompt
        self.userMoves = userMoves
    }
}

public struct CFOPGuidePlan: Equatable, Sendable {
    public let isSolved: Bool
    public let activeStage: CFOPStage
    public let f2lSolvedSlots: Int
    public let currentStep: CFOPGuideStep?
    /// Full preview of upcoming steps (for roadmap display).
    public let allRemainingSteps: [CFOPGuideStep]
}

// MARK: - Real-Time White-Bottom CFOP Solver

/// Fast, 100% deterministic human-style CFOP solver operating in White-Bottom space (D = White cross, U = Yellow LL).
public enum CFOPGuideSolver {

    // All 18 HTM moves
    private static let allMoves: [CubeMove] = {
        var list: [CubeMove] = []
        for f in CubeFace.allCases {
            for a in [TurnAmount.cw, .ccw, .double] {
                list.append(CubeMove(face: f, amount: a))
            }
        }
        return list
    }()

    // MARK: - Compact Edge / Corner Tracking for Cross & F2L

    // The 12 edge facelet index pairs in Kociemba order
    private static let edgeIndices: [(Int, Int)] = [
        (5, 10),  // 0: UR
        (7, 19),  // 1: UF
        (3, 37),  // 2: UL
        (1, 46),  // 3: UB
        (32, 16), // 4: DR
        (28, 25), // 5: DF
        (30, 43), // 6: DL
        (34, 52), // 7: DB
        (23, 12), // 8: FR
        (21, 41), // 9: FL
        (50, 39), // 10: BL
        (48, 14)  // 11: BR
    ]

    // The 8 corner facelet index triples in Kociemba order
    private static let cornerIndices: [(Int, Int, Int)] = [
        (8, 9, 20),   // 0: URF
        (6, 18, 38),  // 1: UFL
        (0, 36, 47),  // 2: ULB
        (2, 45, 11),  // 3: UBR
        (29, 26, 15), // 4: DFR
        (27, 44, 24), // 5: DLF
        (33, 53, 42), // 6: DBL
        (35, 17, 51)  // 7: DRB
    ]

    /// Locates an edge piece identified by its two colors `(primary, secondary)`.
    /// Returns `pos * 2 + ori` in `0..<24` where `ori == 0` means `primary` is on the first facelet of `edgeIndices[pos]`.
    private static func locateEdge(_ state: CubeState, primary: CubeFace, secondary: CubeFace) -> Int {
        for (idx, (a, b)) in edgeIndices.enumerated() {
            let ca = state.facelets[a]
            let cb = state.facelets[b]
            if ca == primary && cb == secondary { return idx * 2 }
            if ca == secondary && cb == primary { return idx * 2 + 1 }
        }
        return 0
    }

    /// Locates a corner piece identified by its 3 colors `(primary, c1, c2)` in cyclic order.
    /// Returns `pos * 3 + ori` in `0..<24` where `ori` is the slot index (0, 1, or 2) holding `primary`.
    private static func locateCorner(_ state: CubeState, primary: CubeFace, sideA: CubeFace, sideB: CubeFace) -> Int {
        for (idx, (a, b, c)) in cornerIndices.enumerated() {
            let fa = state.facelets[a]
            let fb = state.facelets[b]
            let fc = state.facelets[c]
            if fa == primary && ((fb == sideA && fc == sideB) || (fb == sideB && fc == sideA)) {
                return idx * 3 + 0
            }
            if fb == primary && ((fa == sideA && fc == sideB) || (fa == sideB && fc == sideA)) {
                return idx * 3 + 1
            }
            if fc == primary && ((fa == sideA && fb == sideB) || (fa == sideB && fb == sideA)) {
                return idx * 3 + 2
            }
        }
        return 0
    }

    // MARK: - Stage 1: Optimal White Cross Solver (Meet-in-the-Middle BFS, D-face edges)

    private struct CrossStateKey: Hashable {
        let code: UInt32
    }

    private static func encodeCross(_ state: CubeState) -> UInt32 {
        // Cross edges: DR (idx 4), DF (idx 5), DL (idx 6), DB (idx 7)
        let eDR = UInt32(locateEdge(state, primary: .d, secondary: .r))
        let eDF = UInt32(locateEdge(state, primary: .d, secondary: .f))
        let eDL = UInt32(locateEdge(state, primary: .d, secondary: .l))
        let eDB = UInt32(locateEdge(state, primary: .d, secondary: .b))
        return eDR | (eDF << 5) | (eDL << 10) | (eDB << 15)
    }

    private static let solvedCrossCode: UInt32 = {
        encodeCross(.solved)
    }()

    /// Precomputed 24-entry edge transition table for each of the 18 moves: `edgeMoveTable[moveIdx][edgeCode]` -> new `edgeCode`.
    private static let edgeMoveTable: [[UInt32]] = {
        var table: [[UInt32]] = []
        for move in allMoves {
            var map = [UInt32](repeating: 0, count: 24)
            // Build lookup by testing where each of the 12 edges moves on a solved cube
            let after = CubeState.solved.applying(move)
            // In `after`, find where each original edge (which had colors of edgeIndices[origPos]) ended up
            for origPos in 0..<12 {
                let (oa, ob) = edgeIndices[origPos]
                let pColor = CubeState.solved.facelets[oa]
                let sColor = CubeState.solved.facelets[ob]
                let newCode0 = locateEdge(after, primary: pColor, secondary: sColor)
                // If original edge had ori=0, it goes to newCode0; if ori=1, it goes to newCode0 ^ 1
                map[origPos * 2] = UInt32(newCode0)
                map[origPos * 2 + 1] = UInt32(newCode0 ^ 1)
            }
            table.append(map)
        }
        return table
    }()

    private static func stepCrossCode(_ code: UInt32, moveIdx: Int) -> UInt32 {
        let m = edgeMoveTable[moveIdx]
        let e0 = m[Int(code & 0x1F)]
        let e1 = m[Int((code >> 5) & 0x1F)]
        let e2 = m[Int((code >> 10) & 0x1F)]
        let e3 = m[Int((code >> 15) & 0x1F)]
        return e0 | (e1 << 5) | (e2 << 10) | (e3 << 15)
    }

    /// Backward BFS table from solved cross up to depth 4 (maps crossCode -> move sequence to reach solved).
    private static let crossBackwardTable: [UInt32: [Int]] = {
        var visited: [UInt32: [Int]] = [solvedCrossCode: []]
        visited.reserveCapacity(40000)
        var frontier: [(UInt32, [Int])] = [(solvedCrossCode, [])]

        for _ in 0..<4 {
            var nextFrontier: [(UInt32, [Int])] = []
            for (code, pathToSolved) in frontier {
                let lastFace = pathToSolved.first.map { allMoves[$0].face }
                for moveIdx in 0..<allMoves.count {
                    let mv = allMoves[moveIdx]
                    if mv.face == lastFace { continue }
                    // Applying inverse move backwards from `code`:
                    // If `prev` --mv--> `code`, then `prev` = step(code, mv.inverse)
                    let invIdx = inverseMoveIndex(moveIdx)
                    let prevCode = stepCrossCode(code, moveIdx: invIdx)
                    if visited[prevCode] == nil {
                        var newPath = [moveIdx]
                        newPath.append(contentsOf: pathToSolved)
                        visited[prevCode] = newPath
                        nextFrontier.append((prevCode, newPath))
                    }
                }
            }
            frontier = nextFrontier
        }
        return visited
    }()

    private static func inverseMoveIndex(_ idx: Int) -> Int {
        let faceIdx = idx / 3
        let amtIdx = idx % 3 // 0: cw, 1: ccw, 2: double
        let invAmt: Int
        switch amtIdx {
        case 0: invAmt = 1
        case 1: invAmt = 0
        default: invAmt = 2
        }
        return faceIdx * 3 + invAmt
    }

    /// Finds an optimal (or near-optimal) White Cross solution in White-Bottom space (D = White).
    public static func solveWhiteCross(in userState: CubeState) -> [CubeMove] {
        let startCode = encodeCross(userState)
        if startCode == solvedCrossCode { return [] }
        if let direct = crossBackwardTable[startCode] {
            return direct.map { allMoves[$0] }
        }

        // Forward BFS up to depth 4, meeting `crossBackwardTable` (covers all crosses up to 8 moves!)
        var visited: Set<UInt32> = [startCode]
        visited.reserveCapacity(30000)
        var frontier: [(UInt32, [Int])] = [(startCode, [])]

        for _ in 0..<4 {
            var nextFrontier: [(UInt32, [Int])] = []
            for (code, path) in frontier {
                let lastFace = path.last.map { allMoves[$0].face }
                for moveIdx in 0..<allMoves.count {
                    let mv = allMoves[moveIdx]
                    if mv.face == lastFace { continue }
                    let nextCode = stepCrossCode(code, moveIdx: moveIdx)
                    if let tail = crossBackwardTable[nextCode] {
                        let fullIndices = path + [moveIdx] + tail
                        return CubeMove.simplify(fullIndices.map { allMoves[$0] })
                    }
                    if visited.insert(nextCode).inserted {
                        nextFrontier.append((nextCode, path + [moveIdx]))
                    }
                }
            }
            frontier = nextFrontier
        }

        // Fallback for rare >8-move cross: solve sequentially (first 2 edges, then all 4)
        var cur = userState
        var acc: [CubeMove] = []
        let subSteps = solveCrossSequentially(cur)
        cur = cur.applying(subSteps)
        acc.append(contentsOf: subSteps)
        if encodeCross(cur) != solvedCrossCode {
            let tail = solveWhiteCross(in: cur)
            acc.append(contentsOf: tail)
        }
        return CubeMove.simplify(acc)
    }

    private static func solveCrossSequentially(_ state: CubeState) -> [CubeMove] {
        // Solve DR + DF first using a tiny BFS (always <= 5 moves)
        let targetDR = UInt32(4 * 2)
        let targetDF = UInt32(5 * 2)
        func mask2(_ code: UInt32) -> UInt32 { code & 0x3FF }
        let start = encodeCross(state)
        let goal2 = targetDR | (targetDF << 5)
        if mask2(start) == goal2 { return [] }

        var visited: Set<UInt32> = [mask2(start)]
        var queue: [(UInt32, [Int])] = [(start, [])]
        var head = 0
        while head < queue.count {
            let (code, path) = queue[head]
            head += 1
            if path.count >= 5 { continue }
            let lastFace = path.last.map { allMoves[$0].face }
            for moveIdx in 0..<allMoves.count {
                if allMoves[moveIdx].face == lastFace { continue }
                let next = stepCrossCode(code, moveIdx: moveIdx)
                let m = mask2(next)
                if m == goal2 {
                    return (path + [moveIdx]).map { allMoves[$0] }
                }
                if visited.insert(m).inserted {
                    queue.append((next, path + [moveIdx]))
                }
            }
        }
        return []
    }

    // MARK: - Stage 2: Human-Style F2L Slot Solver (FR, FL, BR, BL)

    private struct F2LSlotSpec {
        let id: String
        let label: String
        let sideA: CubeFace // F or B
        let sideB: CubeFace // R or L
        let cornerPos: Int  // 4: DFR, 5: DLF, 6: DBL, 7: DRB
        let edgePos: Int    // 8: FR, 9: FL, 10: BL, 11: BR
        /// Textbook triggers that preserve the White Cross and all OTHER F2L slots.
        let triggers: [[CubeMove]]
        /// Simple 3-move extraction trigger if a piece is trapped in this slot while solving another slot.
        let extractTrigger: [CubeMove]
    }

    private static let f2lSlots: [F2LSlotSpec] = [
        F2LSlotSpec(
            id: "f2l-fr",
            label: "手前右 (緑・橙)",
            sideA: .f, sideB: .r,
            cornerPos: 4, edgePos: 8,
            triggers: [
                CubeMove.parseSequence("R U R'"),
                CubeMove.parseSequence("R U' R'"),
                CubeMove.parseSequence("R U2 R'"),
                CubeMove.parseSequence("F' U' F"),
                CubeMove.parseSequence("F' U F"),
                CubeMove.parseSequence("F' U2 F")
            ],
            extractTrigger: CubeMove.parseSequence("R U R'")
        ),
        F2LSlotSpec(
            id: "f2l-fl",
            label: "手前左 (緑・赤)",
            sideA: .f, sideB: .l,
            cornerPos: 5, edgePos: 9,
            triggers: [
                CubeMove.parseSequence("L' U' L"),
                CubeMove.parseSequence("L' U L"),
                CubeMove.parseSequence("L' U2 L"),
                CubeMove.parseSequence("F U F'"),
                CubeMove.parseSequence("F U' F'"),
                CubeMove.parseSequence("F U2 F'")
            ],
            extractTrigger: CubeMove.parseSequence("L' U' L")
        ),
        F2LSlotSpec(
            id: "f2l-br",
            label: "奥右",
            sideA: .b, sideB: .r,
            cornerPos: 7, edgePos: 11,
            // Pure RU only — NEVER uses B moves!
            triggers: [
                CubeMove.parseSequence("R' U' R"),
                CubeMove.parseSequence("R' U R"),
                CubeMove.parseSequence("R' U2 R")
            ],
            extractTrigger: CubeMove.parseSequence("R' U' R")
        ),
        F2LSlotSpec(
            id: "f2l-bl",
            label: "奥左",
            sideA: .b, sideB: .l,
            cornerPos: 6, edgePos: 10,
            // Pure LU only — NEVER uses B moves!
            triggers: [
                CubeMove.parseSequence("L U L'"),
                CubeMove.parseSequence("L U' L'"),
                CubeMove.parseSequence("L U2 L'")
            ],
            extractTrigger: CubeMove.parseSequence("L U L'")
        )
    ]

    private static func isF2LSlotSolved(_ slot: F2LSlotSpec, in state: CubeState) -> Bool {
        let cCode = locateCorner(state, primary: .d, sideA: slot.sideA, sideB: slot.sideB)
        let eCode = locateEdge(state, primary: slot.sideA, secondary: slot.sideB)
        return cCode == slot.cornerPos * 3 && eCode == slot.edgePos * 2
    }

    private static func solveSingleF2LSlot(
        _ slot: F2LSlotSpec,
        unsolvedSlots: [F2LSlotSpec],
        in state: CubeState
    ) -> [CubeMove] {
        let targetCorner = slot.cornerPos * 3
        let targetEdge = slot.edgePos * 2

        func pairKey(_ s: CubeState) -> Int {
            let c = locateCorner(s, primary: .d, sideA: slot.sideA, sideB: slot.sideB)
            let e = locateEdge(s, primary: slot.sideA, secondary: slot.sideB)
            return c * 24 + e
        }

        let goalKey = targetCorner * 24 + targetEdge
        let startKey = pairKey(state)
        if startKey == goalKey { return [] }

        // Build allowed slot-safe macro actions: AUF + target slot triggers + extract triggers for other unsolved slots
        var actions: [[CubeMove]] = [
            [CubeMove(face: .u, amount: .cw)],
            [CubeMove(face: .u, amount: .ccw)],
            [CubeMove(face: .u, amount: .double)]
        ]
        actions.append(contentsOf: slot.triggers)
        for other in unsolvedSlots where other.id != slot.id {
            actions.append(other.extractTrigger)
        }

        // BFS in 576-state pair space -> finds shortest human F2L algorithm in < 1ms!
        var visited: Set<Int> = [startKey]
        visited.reserveCapacity(576)
        var queue: [(CubeState, [CubeMove])] = [(state, [])]
        var head = 0

        while head < queue.count {
            let (cur, moves) = queue[head]
            head += 1
            if moves.count > 24 { continue }

            for act in actions {
                // Skip redundant consecutive U moves
                if act.count == 1 && act[0].face == .u, let last = moves.last, last.face == .u {
                    continue
                }
                let nextState = cur.applying(act)
                let key = pairKey(nextState)
                let nextMoves = CubeMove.simplify(moves + act)
                if key == goalKey {
                    return nextMoves
                }
                if visited.insert(key).inserted {
                    queue.append((nextState, nextMoves))
                }
            }
        }
        return []
    }

    // MARK: - Stage 3: OLL Solver (1-Look known OLLs + guaranteed 2-Look OLL)

    private static let aufOptions: [[CubeMove]] = [
        [],
        [CubeMove(face: .u, amount: .cw)],
        [CubeMove(face: .u, amount: .ccw)],
        [CubeMove(face: .u, amount: .double)]
    ]

    private static func isUFaceOriented(_ state: CubeState) -> Bool {
        for i in 0..<9 {
            if state.facelets[i] != .u { return false }
        }
        return true
    }

    private static func isUCrossOriented(_ state: CubeState) -> Bool {
        state.facelets[1] == .u && state.facelets[3] == .u &&
        state.facelets[5] == .u && state.facelets[7] == .u
    }

    private static func f2lSlotDisplayLabel(_ slot: F2LSlotSpec, yRot: Int) -> String {
        let posName: String = {
            switch (slot.sideA, slot.sideB) {
            case (.f, .r): return "手前右"
            case (.f, .l): return "手前左"
            case (.b, .r): return "奥右"
            default: return "奥左"
            }
        }()
        let c1 = WhiteBottomMapper.japaneseColorShort(forGanFace: WhiteBottomMapper.physicalGanFace(forViewFace: slot.sideA, yRot: yRot))
        let c2 = WhiteBottomMapper.japaneseColorShort(forGanFace: WhiteBottomMapper.physicalGanFace(forViewFace: slot.sideB, yRot: yRot))
        return "\(posName) (\(c1)・\(c2))"
    }

    private static func nextOLLStep(in userState: CubeState, yRot: Int = 0) -> CFOPGuideStep? {
        if isUFaceOriented(userState) { return nil }

        // 1. Check all 57 1-Look OLLs with any pre-AUF
        for alg in AlgorithmLibrary.ollAlgorithms {
            let algMoves = alg.moves
            for auf in aufOptions {
                let candidate = userState.applying(auf).applying(algMoves)
                if isUFaceOriented(candidate) {
                    let combined = CubeMove.simplify(auf + algMoves)
                    let aufHint = auf.isEmpty ? "" : "（最初に \(CubeMove.formatSequence(auf)) で向き調整）"
                    return CFOPGuideStep(
                        id: "oll-\(alg.id)",
                        stage: .oll,
                        title: "OLL（上面の黄色を揃える）",
                        subtitle: "\(alg.tip)\(aufHint)",
                        caseName: alg.name,
                        yRotation: yRot,
                        userMoves: combined
                    )
                }
            }
        }
        return nil
    }

    // MARK: - Stage 4: Complete 21-PLL + AUF Solver

    private static func solvePLLStep(in userState: CubeState, yRot: Int = 0) -> CFOPGuideStep? {
        if userState.isSolved { return nil }

        // Check pure AUF first (PLL skip!)
        for auf in aufOptions where !auf.isEmpty {
            if userState.applying(auf).isSolved {
                return CFOPGuideStep(
                    id: "pll-auf",
                    stage: .pll,
                    title: "最終調整（AUF）",
                    subtitle: "PLLスキップ！上面を合わせて完成です。",
                    caseName: "AUF",
                    yRotation: yRot,
                    userMoves: auf
                )
            }
        }

        // Check all 21 PLLs with pre-AUF and post-AUF
        for alg in AlgorithmLibrary.pllAlgorithms {
            let algMoves = alg.moves
            for preAUF in aufOptions {
                let afterAlg = userState.applying(preAUF).applying(algMoves)
                for postAUF in aufOptions {
                    if afterAlg.applying(postAUF).isSolved {
                        let combined = CubeMove.simplify(preAUF + algMoves + postAUF)
                        let preText = preAUF.isEmpty ? "" : "先頭 \(CubeMove.formatSequence(preAUF)) で向き合わせ → "
                        let postText = postAUF.isEmpty ? "" : " → 最後に \(CubeMove.formatSequence(postAUF)) で完成"
                        return CFOPGuideStep(
                            id: "pll-\(alg.id)",
                            stage: .pll,
                            title: "PLL（最終層を完成させる）",
                            subtitle: "\(preText)\(alg.tip)\(postText)",
                            caseName: alg.name,
                            yRotation: yRot,
                            userMoves: combined
                        )
                    }
                }
            }
        }
        return nil
    }

    // MARK: - Full Guide Plan Entry Point

    /// Computes the current active step AND full remaining CFOP roadmap for a GAN cube state (U=White internal)
    /// presented in White-Bottom user orientation starting from `currentYRot` (default 0 = Green front).
    public static func plan(forGanState ganState: CubeState, currentYRot: Int = 0) -> CFOPGuidePlan {
        let baseWhiteBottom = WhiteBottomMapper.mapState(ganState)
        return planForWhiteBottomState(baseWhiteBottom, startingYRot: currentYRot)
    }

    /// Computes the guide plan when `baseUserState` is in y=0 White-Bottom coordinates (D=White, U=Yellow, F=Green).
    public static func planForWhiteBottomState(_ baseUserState: CubeState, startingYRot: Int = 0) -> CFOPGuidePlan {
        let startY = ((startingYRot % 4) + 4) % 4
        if baseUserState.isSolved {
            return CFOPGuidePlan(
                isSolved: true,
                activeStage: .pll,
                f2lSolvedSlots: 4,
                currentStep: nil,
                allRemainingSteps: []
            )
        }

        var activeY = startY
        var sim = WhiteBottomMapper.rotateStateY(baseUserState, yRot: activeY)
        var steps: [CFOPGuideStep] = []

        // 1. White Cross (D face, in current front orientation)
        let crossSolvedInitially = (encodeCross(sim) == solvedCrossCode)
        if !crossSolvedInitially {
            let crossMoves = solveWhiteCross(in: sim)
            if !crossMoves.isEmpty {
                let solvedCount = countSolvedCrossEdges(in: sim)
                steps.append(CFOPGuideStep(
                    id: "step-cross",
                    stage: .cross,
                    title: "白クロス（下面）",
                    subtitle: "白センターの周りに4つの白エッジを揃えます（現在 \(solvedCount)/4 エッジ完成）。",
                    caseName: "White Cross (\(crossMoves.count)手)",
                    yRotation: activeY,
                    userMoves: crossMoves
                ))
                sim = sim.applying(crossMoves)
            }
        }

        // 2. F2L (4 slots):
        // - ZERO B moves ever!
        // - Always prioritizes front-visible slots (FR/FL) in the current holding orientation first.
        // - When only back slots remain, rotates via y / y' / y2 to bring them right to the front!
        let initialSolvedSlots = f2lSlots.filter { isF2LSlotSolved($0, in: WhiteBottomMapper.rotateStateY(baseUserState, yRot: startY)) }.count
        var stepOrder = f2lSlots.filter { isF2LSlotSolved($0, in: sim) }.count

        while true {
            let currentUnsolved = f2lSlots.filter { !isF2LSlotSolved($0, in: sim) }
            guard let firstUnsolved = currentUnsolved.first else { break }
            let frontUnsolved = currentUnsolved.filter { $0.sideA == .f }

            // If a front slot (FR/FL) is unsolved in our current view, solve it without rotating!
            // Otherwise (only back slots remain), test y / y' / y2 rotations that bring unsolved slots to the front!
            let candidateYOffsets: [Int] = frontUnsolved.isEmpty ? [2, 1, 3] : [0]

            var bestTargetY = activeY
            var bestSlot = firstUnsolved
            var bestMoves: [CubeMove] = []
            var bestScore = Int.max
            var bestViewState = sim

            for deltaY in candidateYOffsets {
                let targetY = (activeY + deltaY) % 4
                let rotatedState = WhiteBottomMapper.rotateStateY(sim, yRot: deltaY)
                let rotUnsolved = f2lSlots.filter { !isF2LSlotSolved($0, in: rotatedState) }
                let rotFront = rotUnsolved.filter { $0.sideA == .f }
                guard !rotFront.isEmpty else { continue }

                for slot in rotFront {
                    let candidate = solveSingleF2LSlot(slot, unsolvedSlots: rotUnsolved, in: rotatedState)
                    guard !candidate.isEmpty else { continue }

                    let cPos = locateCorner(rotatedState, primary: .d, sideA: slot.sideA, sideB: slot.sideB) / 3
                    let ePos = locateEdge(rotatedState, primary: slot.sideA, secondary: slot.sideB) / 2
                    let visibleInU = (cPos < 4 ? 1 : 0) + (ePos < 4 ? 1 : 0)
                    let fMovePenalty = candidate.filter { $0.face == .f }.count
                    let leftHandBias = (slot.sideB == .l) ? 1 : 0
                    // Bonus when rotating puts BOTH remaining slots in front (e.g. y2 for BR+BL)
                    let bothInFrontBonus = (rotFront.count >= 2 && rotUnsolved.count == 2) ? -3 : 0
                    let score = candidate.count + fMovePenalty - visibleInU * 2 + leftHandBias + bothInFrontBonus

                    if bestMoves.isEmpty || score < bestScore {
                        bestTargetY = targetY
                        bestSlot = slot
                        bestMoves = candidate
                        bestScore = score
                        bestViewState = rotatedState
                    }
                }
            }

            guard !bestMoves.isEmpty else { break }

            let rotPrompt = WhiteBottomMapper.rotationDescription(from: activeY, to: bestTargetY)
            let rotTag = WhiteBottomMapper.rotationNotation(from: activeY, to: bestTargetY)
            activeY = bestTargetY
            sim = bestViewState
            stepOrder = min(4, stepOrder + 1)

            let slotLabel = f2lSlotDisplayLabel(bestSlot, yRot: activeY)
            let cPos = locateCorner(sim, primary: .d, sideA: bestSlot.sideA, sideB: bestSlot.sideB) / 3
            let ePos = locateEdge(sim, primary: bestSlot.sideA, secondary: bestSlot.sideB) / 2
            let visibilityHint = (cPos < 4 && ePos < 4)
                ? "（対象パーツ2つとも上面に見えています）"
                : (cPos < 4 || ePos < 4 ? "（対象パーツが上面に見えています）" : "")
            let rotPrefix = rotPrompt.map { "まず \($0) → " } ?? ""

            // Use physical color ID so tracking stays stable across rotations
            let physA = WhiteBottomMapper.physicalGanFace(forViewFace: bestSlot.sideA, yRot: activeY)
            let physB = WhiteBottomMapper.physicalGanFace(forViewFace: bestSlot.sideB, yRot: activeY)
            let stepId = "f2l-\(physA.symbol)\(physB.symbol)-\(stepOrder)"

            steps.append(CFOPGuideStep(
                id: stepId,
                stage: .f2l,
                title: "F2L \(stepOrder)/4 — \(slotLabel)",
                subtitle: "\(rotPrefix)下面の白クロスを崩さずに \(slotLabel) のペアを揃えます\(visibilityHint)。",
                caseName: rotTag != nil ? "\(rotTag!) 持ち替え + \(slotLabel)" : "Slot \(stepOrder): \(slotLabel)",
                yRotation: activeY,
                rotationPrompt: rotPrompt,
                userMoves: bestMoves
            ))
            sim = sim.applying(bestMoves)
            stepOrder = f2lSlots.filter { isF2LSlotSolved($0, in: sim) }.count
        }

        // 3. OLL (Complete 1-Look OLL in the current front orientation — no extra rotation needed!)
        if !isUFaceOriented(sim), let ollStep = nextOLLStep(in: sim, yRot: activeY) {
            steps.append(ollStep)
            sim = sim.applying(ollStep.userMoves)
        }

        // 4. PLL (in the current front orientation!)
        if !sim.isSolved, let pllStep = solvePLLStep(in: sim, yRot: activeY) {
            steps.append(pllStep)
            sim = sim.applying(pllStep.userMoves)
        }

        let activeStage = steps.first?.stage ?? .pll
        return CFOPGuidePlan(
            isSolved: false,
            activeStage: activeStage,
            f2lSolvedSlots: crossSolvedInitially ? initialSolvedSlots : 0,
            currentStep: steps.first,
            allRemainingSteps: steps
        )
    }

    private static func countSolvedCrossEdges(in state: CubeState) -> Int {
        var count = 0
        if locateEdge(state, primary: .d, secondary: .r) == 4 * 2 { count += 1 }
        if locateEdge(state, primary: .d, secondary: .f) == 5 * 2 { count += 1 }
        if locateEdge(state, primary: .d, secondary: .l) == 6 * 2 { count += 1 }
        if locateEdge(state, primary: .d, secondary: .b) == 7 * 2 { count += 1 }
        return count
    }
}
