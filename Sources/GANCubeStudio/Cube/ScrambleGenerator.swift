import Foundation

public enum ScrambleGenerator {
    /// Generates a WCA-style 3x3 scramble of `length` moves (default 20).
    /// Avoids consecutive moves on the same face and redundant opposite-face triplets (e.g. R L R).
    public static func generate(length: Int = 20) -> [CubeMove] {
        var moves: [CubeMove] = []
        moves.reserveCapacity(length)
        let faces = CubeFace.allCases
        let amounts: [TurnAmount] = [.cw, .ccw, .double]

        while moves.count < length {
            let candidate = faces.randomElement()!
            if let last = moves.last {
                if candidate == last.face { continue }
                if moves.count >= 2 {
                    let prev2 = moves[moves.count - 2]
                    if candidate.axis == last.face.axis && candidate == prev2.face {
                        continue
                    }
                }
            }
            moves.append(CubeMove(face: candidate, amount: amounts.randomElement()!))
        }
        return moves
    }
}

/// Interactive scramble guide that tracks live quarter-turn moves from the smart cube,
/// supports R2 being executed as either (R, R) or (R', R'), and displays exact recovery
/// undo moves whenever the user makes a mistake.
public struct ScrambleTracker: Equatable {
    public let targetMoves: [CubeMove]
    public let targetState: CubeState

    /// Index of the next move in `targetMoves` to execute.
    public private(set) var currentIndex: Int = 0
    /// If current move is a double turn (e.g. R2) and user completed the first quarter turn, records which direction.
    public private(set) var halfTurnCompleted: CubeMove? = nil
    /// Stack of wrong moves made since diverging from the scramble path (undo in reverse order).
    public private(set) var divergenceStack: [CubeMove] = []

    public var isCompleted: Bool {
        currentIndex >= targetMoves.count && divergenceStack.isEmpty && halfTurnCompleted == nil
    }

    public var hasMistake: Bool {
        !divergenceStack.isEmpty
    }

    /// Exact moves required to undo any mistakes and get back on track.
    public var recoveryMoves: [CubeMove] {
        CubeMove.simplify(divergenceStack.reversed().map(\.inverse))
    }

    /// The single next recommended move to display prominently.
    public var nextExpectedMove: CubeMove? {
        if let recovery = recoveryMoves.first {
            return recovery
        }
        if let half = halfTurnCompleted {
            return half
        }
        guard currentIndex < targetMoves.count else { return nil }
        return targetMoves[currentIndex]
    }

    public init(targetMoves: [CubeMove], startState: CubeState = .solved) {
        self.targetMoves = targetMoves
        self.targetState = startState.applying(targetMoves)
    }

    /// Feeds a live move from the cube and updates tracking state.
    public mutating func applyMove(_ move: CubeMove, currentCubeState: CubeState? = nil) {
        // Fast check: if the physical cube already matches the exact target scrambled state!
        if let state = currentCubeState, state == targetState {
            currentIndex = targetMoves.count
            halfTurnCompleted = nil
            divergenceStack.removeAll()
            return
        }

        // If already off-track, check if this move cancels the mistake stack
        if !divergenceStack.isEmpty {
            divergenceStack.append(move)
            divergenceStack = CubeMove.simplify(divergenceStack)
            return
        }

        guard currentIndex < targetMoves.count else {
            divergenceStack.append(move)
            return
        }

        let expected = targetMoves[currentIndex]

        if let half = halfTurnCompleted {
            if move.face == expected.face {
                if move.amount == half.amount {
                    // Completed the 180-degree turn (e.g. R then R, or R' then R')
                    halfTurnCompleted = nil
                    currentIndex += 1
                    return
                } else if move.amount == half.amount.inverse {
                    // Undid the first half-turn
                    halfTurnCompleted = nil
                    return
                }
            }
            // Wrong face while mid-half-turn: push the half-turn + new move onto divergence
            divergenceStack.append(half)
            divergenceStack.append(move)
            divergenceStack = CubeMove.simplify(divergenceStack)
            halfTurnCompleted = nil
            return
        }

        if move == expected {
            currentIndex += 1
        } else if expected.amount == .double && move.face == expected.face && (move.amount == .cw || move.amount == .ccw) {
            halfTurnCompleted = move
        } else {
            // Wrong move
            divergenceStack.append(move)
        }
    }
}
