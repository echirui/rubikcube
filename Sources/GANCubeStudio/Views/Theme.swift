import SwiftUI

public enum AppTheme {
    public static func color(for stage: CFOPStage) -> Color {
        switch stage {
        case .cross: return Color(red: 0.20, green: 0.65, blue: 1.00)
        case .f2l: return Color(red: 0.18, green: 0.80, blue: 0.50)
        case .oll: return Color(red: 1.00, green: 0.72, blue: 0.16)
        case .pll: return Color(red: 0.88, green: 0.34, blue: 0.56)
        }
    }

    public static func color(for face: CubeFace) -> Color {
        switch face {
        case .u: return Color(red: 0.96, green: 0.97, blue: 0.99)
        case .d: return Color(red: 1.00, green: 0.84, blue: 0.08)
        case .f: return Color(red: 0.06, green: 0.74, blue: 0.36)
        case .b: return Color(red: 0.10, green: 0.42, blue: 0.95)
        case .r: return Color(red: 0.90, green: 0.18, blue: 0.20)
        case .l: return Color(red: 1.00, green: 0.47, blue: 0.08)
        }
    }
}

/// Compact 2D top-layer (U face + surrounding upper-row side stickers) pattern preview for OLL/PLL/F2L cases.
public struct TopLayerPatternView: View {
    public let state: CubeState
    public let size: CGFloat

    public init(state: CubeState, size: CGFloat = 68) {
        self.state = state
        self.size = size
    }

    public var body: some View {
        let cell = size * 0.24
        let strip = size * 0.09
        let gap = size * 0.03

        VStack(spacing: gap) {
            // Back top strip: B face indices 47(ULB), 46(UB), 45(UBR)
            HStack(spacing: gap) {
                Color.clear.frame(width: strip, height: strip)
                sticker(state.facelets[47], w: cell, h: strip)
                sticker(state.facelets[46], w: cell, h: strip)
                sticker(state.facelets[45], w: cell, h: strip)
                Color.clear.frame(width: strip, height: strip)
            }

            // Middle 3 rows: L strip + U 3x3 + R strip
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: gap) {
                    // L top row: 36(ULB), 37(UL), 38(UFL)
                    sticker(state.facelets[36 + row], w: strip, h: cell)
                    ForEach(0..<3, id: \.self) { col in
                        sticker(state.facelets[row * 3 + col], w: cell, h: cell)
                    }
                    // R top row: 11(UBR), 10(UR), 9(URF)
                    sticker(state.facelets[11 - row], w: strip, h: cell)
                }
            }

            // Front top strip: F face indices 18(UFL), 19(UF), 20(URF)
            HStack(spacing: gap) {
                Color.clear.frame(width: strip, height: strip)
                sticker(state.facelets[18], w: cell, h: strip)
                sticker(state.facelets[19], w: cell, h: strip)
                sticker(state.facelets[20], w: cell, h: strip)
                Color.clear.frame(width: strip, height: strip)
            }
        }
        .padding(4)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func sticker(_ face: CubeFace, w: CGFloat, h: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: max(1.5, min(w, h) * 0.18))
            .fill(AppTheme.color(for: face))
            .frame(width: w, height: h)
            .overlay(
                RoundedRectangle(cornerRadius: max(1.5, min(w, h) * 0.18))
                    .stroke(Color.black.opacity(0.35), lineWidth: 0.6)
            )
    }
}

/// Reusable move-sequence tracker bar used for both Scramble Guide and Algorithm Drills.
public struct MoveTrackerBarView: View {
    public let tracker: ScrambleTracker
    public let title: String
    public let accentColor: Color

    public init(tracker: ScrambleTracker, title: String, accentColor: Color = .accentColor) {
        self.tracker = tracker
        self.title = title
        self.accentColor = accentColor
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: tracker.hasMistake ? "exclamationmark.triangle.fill" : "arrow.triangle.2.circlepath")
                    .font(.headline)
                    .foregroundStyle(tracker.hasMistake ? .red : .primary)

                Spacer()

                if tracker.isCompleted {
                    Label("完了", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                } else if tracker.hasMistake {
                    HStack(spacing: 6) {
                        Text("戻し手順:")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                        ForEach(Array(tracker.recoveryMoves.enumerated()), id: \.offset) { _, m in
                            Text(m.notation)
                                .font(.system(.headline, design: .monospaced).bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.red.opacity(0.22), in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(.red)
                        }
                    }
                } else {
                    Text("\(min(tracker.currentIndex, tracker.targetMoves.count)) / \(tracker.targetMoves.count)")
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            // Wrapping grid of moves
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 42, maximum: 54), spacing: 6)], spacing: 6) {
                ForEach(Array(tracker.targetMoves.enumerated()), id: \.offset) { idx, move in
                    let isDone = idx < tracker.currentIndex
                    let isCurrent = idx == tracker.currentIndex && !tracker.isCompleted
                    let isHalfDone = isCurrent && tracker.halfTurnCompleted != nil

                    Text(move.notation)
                        .font(.system(size: 16, weight: isCurrent ? .bold : .semibold, design: .monospaced))
                        .frame(minWidth: 40, minHeight: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(
                                    isDone ? Color.green.opacity(0.18) :
                                    (isCurrent ? (tracker.hasMistake ? Color.red.opacity(0.25) : accentColor.opacity(0.26)) :
                                    Color.secondary.opacity(0.10))
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(
                                    isCurrent ? (tracker.hasMistake ? Color.red : accentColor) :
                                    (isDone ? Color.green.opacity(0.35) : Color.clear),
                                    lineWidth: isCurrent ? 2 : 1
                                )
                        )
                        .foregroundStyle(
                            isDone ? Color.green :
                            (isCurrent ? (tracker.hasMistake ? Color.red : Color.primary) : Color.secondary)
                        )
                        .overlay(alignment: .topTrailing) {
                            if isHalfDone {
                                Text("1/2")
                                    .font(.system(size: 8, weight: .bold))
                                    .padding(.horizontal, 3)
                                    .background(Color.orange, in: Capsule())
                                    .foregroundStyle(.white)
                                    .offset(x: 4, y: -4)
                            }
                        }
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Compact virtual cube button bar for practicing/testing when no physical cube is connected.
public struct VirtualMovePadView: View {
    public let onMove: (CubeMove) -> Void

    private let cwFaces: [CubeFace] = [.u, .r, .f, .d, .l, .b]

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("仮想キューブ操作（未接続時のテスト用）")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(cwFaces, id: \.self) { face in
                    VStack(spacing: 4) {
                        Button(CubeMove(face: face, amount: .cw).notation) {
                            onMove(CubeMove(face: face, amount: .cw))
                        }
                        .buttonStyle(.bordered)
                        .font(.system(.caption, design: .monospaced).bold())

                        Button(CubeMove(face: face, amount: .ccw).notation) {
                            onMove(CubeMove(face: face, amount: .ccw))
                        }
                        .buttonStyle(.bordered)
                        .font(.system(.caption, design: .monospaced).bold())
                    }
                }
            }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}
