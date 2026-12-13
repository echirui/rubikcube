import Foundation

public enum CFOPStage: String, CaseIterable, Codable, Sendable, Identifiable {
    case cross = "Cross"
    case f2l = "F2L"
    case oll = "OLL"
    case pll = "PLL"

    public var id: String { rawValue }
}

public struct CFOPStageResult: Codable, Sendable, Equatable, Identifiable {
    public var id: String { stage.rawValue }
    public let stage: CFOPStage
    public let durationMs: Int64
    public let moveCount: Int
    public let moves: [CubeMove]
    public let completedAtMs: Int64

    public var durationSeconds: Double { Double(durationMs) / 1000.0 }
    public var tps: Double {
        guard durationMs > 0 else { return 0 }
        return Double(moveCount) / (Double(durationMs) / 1000.0)
    }
}

public struct CFOPAnalysis: Codable, Sendable, Equatable {
    public let crossFace: CubeFace
    public let stages: [CFOPStageResult]
    public let totalDurationMs: Int64
    public let totalMoves: Int
    public let f2lPairsSolved: Int

    public var totalTPS: Double {
        guard totalDurationMs > 0 else { return 0 }
        return Double(totalMoves) / (Double(totalDurationMs) / 1000.0)
    }

    public func stage(_ s: CFOPStage) -> CFOPStageResult? {
        stages.first { $0.stage == s }
    }
}

/// Evaluates CFOP progress on any of the 6 faces as the Cross face (color-neutral support!).
public enum CFOPAnalyzer {
    /// Edge definitions for each face: pairs of (facelet on cross face, facelet on adjacent face, adjacent face).
    private struct EdgeSlot {
        let aIdx: Int
        let aFace: CubeFace
        let bIdx: Int
        let bFace: CubeFace
    }

    private struct CornerSlot {
        let indices: (Int, Int, Int)
        let faces: (CubeFace, CubeFace, CubeFace)
    }

    private struct F2LPairSlot {
        let corner: CornerSlot
        let edge: EdgeSlot
    }

    // All 12 edges with their solved facelet indices and target colors
    private static let allEdges: [EdgeSlot] = [
        EdgeSlot(aIdx: 5, aFace: .u, bIdx: 10, bFace: .r),  // UR
        EdgeSlot(aIdx: 7, aFace: .u, bIdx: 19, bFace: .f),  // UF
        EdgeSlot(aIdx: 3, aFace: .u, bIdx: 37, bFace: .l),  // UL
        EdgeSlot(aIdx: 1, aFace: .u, bIdx: 46, bFace: .b),  // UB
        EdgeSlot(aIdx: 32, aFace: .d, bIdx: 16, bFace: .r), // DR
        EdgeSlot(aIdx: 28, aFace: .d, bIdx: 25, bFace: .f), // DF
        EdgeSlot(aIdx: 30, aFace: .d, bIdx: 43, bFace: .l), // DL
        EdgeSlot(aIdx: 34, aFace: .d, bIdx: 52, bFace: .b), // DB
        EdgeSlot(aIdx: 23, aFace: .f, bIdx: 12, bFace: .r), // FR
        EdgeSlot(aIdx: 21, aFace: .f, bIdx: 41, bFace: .l), // FL
        EdgeSlot(aIdx: 50, aFace: .b, bIdx: 39, bFace: .l), // BL
        EdgeSlot(aIdx: 48, aFace: .b, bIdx: 14, bFace: .r)  // BR
    ]

    // All 8 corners
    private static let allCorners: [CornerSlot] = [
        CornerSlot(indices: (8, 9, 20), faces: (.u, .r, .f)),   // URF
        CornerSlot(indices: (6, 18, 38), faces: (.u, .f, .l)),  // UFL
        CornerSlot(indices: (0, 36, 47), faces: (.u, .l, .b)),  // ULB
        CornerSlot(indices: (2, 45, 11), faces: (.u, .b, .r)),  // UBR
        CornerSlot(indices: (29, 26, 15), faces: (.d, .f, .r)), // DFR
        CornerSlot(indices: (27, 44, 24), faces: (.d, .l, .f)), // DLF
        CornerSlot(indices: (33, 53, 42), faces: (.d, .b, .l)), // DBL
        CornerSlot(indices: (35, 17, 51), faces: (.d, .r, .b))  // DRB
    ]

    private static func isEdgeSolved(_ edge: EdgeSlot, in state: CubeState) -> Bool {
        state.facelets[edge.aIdx] == edge.aFace && state.facelets[edge.bIdx] == edge.bFace
    }

    private static func isCornerSolved(_ corner: CornerSlot, in state: CubeState) -> Bool {
        state.facelets[corner.indices.0] == corner.faces.0 &&
        state.facelets[corner.indices.1] == corner.faces.1 &&
        state.facelets[corner.indices.2] == corner.faces.2
    }

    /// Checks whether all 4 cross edges for `crossFace` are solved.
    public static func isCrossSolved(in state: CubeState, crossFace: CubeFace) -> Bool {
        let crossEdges = allEdges.filter { $0.aFace == crossFace || $0.bFace == crossFace }
        return crossEdges.count == 4 && crossEdges.allSatisfy { isEdgeSolved($0, in: state) }
    }

    /// Returns how many of the 4 F2L corner-edge pairs are solved for `crossFace` (requires Cross solved).
    public static func solvedF2LPairsCount(in state: CubeState, crossFace: CubeFace) -> Int {
        guard isCrossSolved(in: state, crossFace: crossFace) else { return 0 }
        let opposite = crossFace.opposite

        // Corners belonging to the cross layer
        let crossCorners = allCorners.filter {
            $0.faces.0 == crossFace || $0.faces.1 == crossFace || $0.faces.2 == crossFace
        }
        // Middle-layer edges (neither on crossFace nor on opposite face)
        let middleEdges = allEdges.filter {
            $0.aFace != crossFace && $0.bFace != crossFace &&
            $0.aFace != opposite && $0.bFace != opposite
        }

        var count = 0
        for corner in crossCorners {
            let sideFaces = Set([corner.faces.0, corner.faces.1, corner.faces.2]).subtracting([crossFace])
            if let matchingEdge = middleEdges.first(where: { Set([$0.aFace, $0.bFace]) == sideFaces }) {
                if isCornerSolved(corner, in: state) && isEdgeSolved(matchingEdge, in: state) {
                    count += 1
                }
            }
        }
        return count
    }

    public static func isF2LSolved(in state: CubeState, crossFace: CubeFace) -> Bool {
        solvedF2LPairsCount(in: state, crossFace: crossFace) == 4
    }

    /// Checks whether F2L is solved AND all 9 stickers on the last-layer face match that face's center.
    public static func isOLLSolved(in state: CubeState, crossFace: CubeFace) -> Bool {
        guard isF2LSolved(in: state, crossFace: crossFace) else { return false }
        let llFace = crossFace.opposite
        let offset = llFace.rawValue * 9
        for i in 0..<9 {
            if state.facelets[offset + i] != llFace {
                return false
            }
        }
        return true
    }

    /// Detects the active live CFOP phase on the current cube state.
    /// Returns (currentStageInProgress, detectedCrossFace, f2lPairsSolved).
    public static func detectLiveStage(in state: CubeState, preferredCrossFace: CubeFace? = nil) -> (stage: CFOPStage, crossFace: CubeFace, f2lPairs: Int) {
        if state.isSolved {
            return (.pll, preferredCrossFace ?? .d, 4)
        }
        // Check faces in priority order: preferred first, then D (Yellow), U (White), and remaining faces.
        var order: [CubeFace] = []
        if let pref = preferredCrossFace { order.append(pref) }
        for f in [CubeFace.u, .d, .f, .r, .l, .b] where !order.contains(f) {
            order.append(f)
        }

        // First check if OLL is solved on any face
        for face in order where isOLLSolved(in: state, crossFace: face) {
            return (.pll, face, 4)
        }
        // Next check if F2L is solved on any face
        for face in order where isF2LSolved(in: state, crossFace: face) {
            return (.oll, face, 4)
        }
        // Next check best cross + F2L progress
        var bestCross: (face: CubeFace, pairs: Int)? = nil
        for face in order where isCrossSolved(in: state, crossFace: face) {
            let pairs = solvedF2LPairsCount(in: state, crossFace: face)
            if bestCross == nil || pairs > bestCross!.pairs {
                bestCross = (face, pairs)
            }
        }
        if let best = bestCross {
            return (.f2l, best.face, best.pairs)
        }
        return (.cross, preferredCrossFace ?? .u, 0)
    }

    /// Full post-solve CFOP reconstruction from initial scrambled state and timestamped moves.
    public static func analyze(
        initialState: CubeState,
        moves: [TimestampedMove],
        totalDurationMs: Int64
    ) -> CFOPAnalysis {
        let totalTime = max(totalDurationMs, moves.last?.timestampMs ?? 0)
        guard !moves.isEmpty else {
            return CFOPAnalysis(crossFace: .u, stages: [], totalDurationMs: totalTime, totalMoves: 0, f2lPairsSolved: 0)
        }

        // Replay states at every move index
        var states: [CubeState] = [initialState]
        states.reserveCapacity(moves.count + 1)
        var cur = initialState
        for m in moves {
            cur.apply(m.move)
            states.append(cur)
        }

        // Determine which cross face was actually used (the face that first achieved F2L, or first achieved Cross).
        let facePriority: [CubeFace] = [.u, .d, .f, .r, .l, .b]
        var chosenCrossFace: CubeFace = .u

        // Prefer the face that completes F2L earliest (with Cross solved before or at F2L)
        var bestF2LIdx = Int.max
        for face in facePriority {
            if let f2lIdx = states.firstIndex(where: { isF2LSolved(in: $0, crossFace: face) }) {
                if f2lIdx < bestF2LIdx {
                    bestF2LIdx = f2lIdx
                    chosenCrossFace = face
                }
            }
        }
        if bestF2LIdx == Int.max {
            // Fallback to earliest cross face
            var bestCrossIdx = Int.max
            for face in facePriority {
                if let crossIdx = states.firstIndex(where: { isCrossSolved(in: $0, crossFace: face) }) {
                    if crossIdx < bestCrossIdx {
                        bestCrossIdx = crossIdx
                        chosenCrossFace = face
                    }
                }
            }
        }

        // Find milestone move indices (1-based into `states`, i.e., after `idx` moves)
        let crossStateIdx = states.firstIndex(where: { isCrossSolved(in: $0, crossFace: chosenCrossFace) }) ?? moves.count
        let f2lStateIdx = states[crossStateIdx...].firstIndex(where: { isF2LSolved(in: $0, crossFace: chosenCrossFace) }) ?? moves.count
        let ollStateIdx = states[f2lStateIdx...].firstIndex(where: { isOLLSolved(in: $0, crossFace: chosenCrossFace) }) ?? moves.count
        let pllStateIdx = moves.count

        func timeAt(_ stateIdx: Int) -> Int64 {
            if stateIdx <= 0 { return 0 }
            if stateIdx >= moves.count { return totalTime }
            return moves[stateIdx - 1].timestampMs
        }

        func sliceMoves(_ fromStateIdx: Int, _ toStateIdx: Int) -> [CubeMove] {
            guard toStateIdx > fromStateIdx else { return [] }
            let raw = moves[fromStateIdx..<toStateIdx].map(\.move)
            return CubeMove.simplify(raw)
        }

        let tCross = timeAt(crossStateIdx)
        let tF2L = timeAt(f2lStateIdx)
        let tOLL = timeAt(ollStateIdx)
        let tPLL = totalTime

        let mCross = sliceMoves(0, crossStateIdx)
        let mF2L = sliceMoves(crossStateIdx, f2lStateIdx)
        let mOLL = sliceMoves(f2lStateIdx, ollStateIdx)
        let mPLL = sliceMoves(ollStateIdx, pllStateIdx)

        let stageResults: [CFOPStageResult] = [
            CFOPStageResult(stage: .cross, durationMs: max(0, tCross), moveCount: mCross.count, moves: mCross, completedAtMs: tCross),
            CFOPStageResult(stage: .f2l, durationMs: max(0, tF2L - tCross), moveCount: mF2L.count, moves: mF2L, completedAtMs: tF2L),
            CFOPStageResult(stage: .oll, durationMs: max(0, tOLL - tF2L), moveCount: mOLL.count, moves: mOLL, completedAtMs: tOLL),
            CFOPStageResult(stage: .pll, durationMs: max(0, tPLL - tOLL), moveCount: mPLL.count, moves: mPLL, completedAtMs: tPLL)
        ]

        let simplifiedTotal = mCross.count + mF2L.count + mOLL.count + mPLL.count
        let pairs = solvedF2LPairsCount(in: states.last ?? initialState, crossFace: chosenCrossFace)

        return CFOPAnalysis(
            crossFace: chosenCrossFace,
            stages: stageResults,
            totalDurationMs: totalTime,
            totalMoves: simplifiedTotal,
            f2lPairsSolved: pairs
        )
    }
}
