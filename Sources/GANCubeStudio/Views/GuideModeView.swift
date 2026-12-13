import SwiftUI

public struct GuideModeView: View {
    @ObservedObject public var vm: AppViewModel

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 1. Holding Orientation & Color Legend Banner (White on Bottom)
                orientationBanner

                // 2. Live Scramble Card (when scrambling) OR CFOP 4-Stage Progress Bar
                if vm.guideIsScrambling {
                    MoveTrackerBarView(
                        tracker: vm.guideScrambleTracker,
                        title: "スクランブルガイド（完了すると自動で白クロスガイドが始まります）",
                        accentColor: .blue
                    )
                } else {
                    stageProgressBar
                }

                // 3. Main Split: Active Step Guide (Left) + 3D Cube (Right, same orientation as Timer & Solve)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        guideLeftColumn
                            .frame(minWidth: 420, maxWidth: .infinity)
                        guideCubeColumn
                            .frame(width: 340)
                    }

                    VStack(spacing: 16) {
                        guideCubeColumn
                        guideLeftColumn
                    }
                }

                // 4. Upcoming Full CFOP Roadmap (Cross -> F2L 1..4 -> OLL -> PLL)
                if !vm.guideIsScrambling && !vm.guidePlan.allRemainingSteps.isEmpty {
                    roadmapCard
                }
            }
            .padding(20)
        }
        .navigationTitle("ガイドモード（白下面 CFOP）")
        .onAppear {
            vm.recomputeGuidePlan()
        }
    }

    // MARK: - Orientation Banner

    private var orientationBanner: some View {
        let yRot = vm.activeGuideYRot
        let frontColor = WhiteBottomMapper.frontColorName(yRot: yRot)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("現在の基準：下＝白 / 上＝黄 / 正面＝\(frontColor)", systemImage: "hand.raised.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    vm.recomputeGuidePlan()
                } label: {
                    Label("再計算", systemImage: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            // Dynamic color-coded face legend reflecting current front orientation (y / y' / y2)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 6)], spacing: 6) {
                ForEach([CubeFace.u, .d, .f, .b, .r, .l], id: \.self) { viewFace in
                    let ganColorFace = WhiteBottomMapper.physicalGanFace(forViewFace: viewFace, yRot: yRot)
                    faceLegendPill(
                        String(viewFace.symbol),
                        label: WhiteBottomMapper.japaneseFaceHint(for: viewFace, yRot: yRot),
                        color: AppTheme.color(for: ganColorFace)
                    )
                }
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func faceLegendPill(_ symbol: String, label: String, color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 14, height: 14)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black.opacity(0.35), lineWidth: 0.7))
            Text(symbol)
                .font(.system(.caption, design: .monospaced).bold())
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
    }

    // MARK: - 4-Stage Progress Strip

    private var stageProgressBar: some View {
        HStack(spacing: 8) {
            ForEach(CFOPStage.allCases) { stage in
                let st = visualStageState(stage)
                let stageTitle: String = {
                    switch stage {
                    case .cross: return "1. 白クロス"
                    case .f2l: return "2. F2L (\(vm.guidePlan.f2lSolvedSlots)/4)"
                    case .oll: return "3. OLL"
                    case .pll: return "4. PLL"
                    }
                }()
                HStack(spacing: 6) {
                    Image(systemName: st.icon)
                        .font(.caption.bold())
                    Text(stageTitle)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(st.bgColor(stage: stage))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(st == .active ? AppTheme.color(for: stage) : Color.clear, lineWidth: 1.5)
                )
                .foregroundStyle(st.fgColor(stage: stage))
            }
        }
    }

    // MARK: - Left Column (Current Step & Live Move Tracker)

    private var guideLeftColumn: some View {
        VStack(spacing: 14) {
            if vm.guideIsScrambling {
                scramblingGuidanceCard
            } else if vm.guidePlan.isSolved {
                solvedCard
            } else if let step = vm.guidePlan.currentStep {
                activeStepCard(step)
            }

            // Action Buttons
            HStack(spacing: 10) {
                Button {
                    vm.startGuideScramble()
                } label: {
                    Label(vm.guideIsScrambling ? "新規スクランブル" : "スクランブル開始", systemImage: "shuffle")
                }
                .buttonStyle(.borderedProminent)

                if vm.guideIsScrambling {
                    Button {
                        vm.finishGuideScrambleToGuide()
                    } label: {
                        Label("ガイドへ進む", systemImage: "play.fill")
                    }
                    .buttonStyle(.bordered)

                    if !vm.bluetooth.status.isConnected {
                        Button {
                            vm.applyGuideScrambleVirtually()
                        } label: {
                            Label("仮想スクランブル適用", systemImage: "wand.and.stars")
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    Button {
                        vm.recomputeGuidePlan()
                    } label: {
                        Label("現在盤面から再計算", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(.bordered)
                }

                Spacer()

                Button {
                    vm.resetVirtualCubeSolved()
                } label: {
                    Label("完成リセット", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
            }

            if !vm.bluetooth.status.isConnected {
                whiteBottomVirtualPad
            }
        }
    }

    private var scramblingGuidanceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("スクランブル中")
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.22), in: Capsule())
                    .foregroundStyle(.blue)
                Text("白を下面に持ったまま手順通りに崩してください")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            }

            if let next = vm.guideScrambleTracker.nextExpectedMove {
                HStack(spacing: 14) {
                    Text(next.notation)
                        .font(.system(size: 36, weight: .black, design: .monospaced))
                        .frame(minWidth: 68, minHeight: 54)
                        .background(
                            (vm.guideScrambleTracker.hasMistake ? Color.red : Color.blue).opacity(0.22),
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(vm.guideScrambleTracker.hasMistake ? Color.red : Color.blue, lineWidth: 2)
                        )
                        .foregroundStyle(vm.guideScrambleTracker.hasMistake ? .red : .blue)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(vm.guideScrambleTracker.hasMistake ? "間違いを戻す手順" : "次に回す面")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(vm.guideScrambleTracker.hasMistake ? .red : .secondary)
                        Text(moveJapaneseInstruction(next))
                            .font(.headline)
                        Text("20手完了すると自動で「白クロス → F2L → OLL → PLL」ガイドに切り替わります。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(12)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var solvedCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 54))
                .foregroundStyle(.green)

            Text("キューブ完成！")
                .font(.title.bold())

            Text("「スクランブル開始」を押して手順通りに崩すか、キューブを自由に回すと白クロス → F2L → OLL → PLL のガイドが始まります。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func activeStepCard(_ step: CFOPGuideStep) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(alignment: .center, spacing: 10) {
                Text(step.stage.rawValue)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(AppTheme.color(for: step.stage).opacity(0.22), in: Capsule())
                    .foregroundStyle(AppTheme.color(for: step.stage))

                VStack(alignment: .leading, spacing: 2) {
                    Text(step.title)
                        .font(.title3.bold())
                    if let name = step.caseName {
                        Text(name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.color(for: step.stage))
                    }
                }

                Spacer()

                // Show 2D yellow top-layer diagram during OLL / PLL!
                if step.stage == .oll || step.stage == .pll {
                    let viewState = WhiteBottomMapper.ganToViewState(vm.cubeState, yRot: step.yRotation)
                    WhiteBottomTopLayerView(userState: viewState, yRot: step.yRotation, size: 64)
                }
            }

            // Prominent Cube Rotation Banner when F2L requires y / y' / y2 instead of B moves!
            if let rotPrompt = step.rotationPrompt {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("持ち替え指示（B面を使わずに手前で回します）")
                            .font(.caption.bold())
                            .foregroundStyle(.orange)
                        Text(rotPrompt)
                            .font(.headline)
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.orange.opacity(0.5), lineWidth: 1.5)
                )
            }

            Text(step.subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            // Prominent Next Move Indicator
            if let tracker = vm.guideStepTracker, let next = tracker.nextExpectedMove {
                HStack(spacing: 14) {
                    Text(next.notation)
                        .font(.system(size: 36, weight: .black, design: .monospaced))
                        .frame(minWidth: 68, minHeight: 54)
                        .background(
                            (tracker.hasMistake ? Color.red : AppTheme.color(for: step.stage)).opacity(0.22),
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(tracker.hasMistake ? Color.red : AppTheme.color(for: step.stage), lineWidth: 2)
                        )
                        .foregroundStyle(tracker.hasMistake ? .red : AppTheme.color(for: step.stage))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(tracker.hasMistake ? "間違いを戻す手順" : "次に回す面")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(tracker.hasMistake ? .red : .secondary)
                        Text(moveJapaneseInstruction(next))
                            .font(.headline)
                        Text(tracker.hasMistake
                            ? "戻したら元のガイドに復帰します（または「再計算」で現在盤面からやり直し）"
                            : "白を下に持った状態で回してください")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                }
                .padding(12)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }

            // Live Move-by-Move Tracker Bar
            if let tracker = vm.guideStepTracker {
                MoveTrackerBarView(
                    tracker: tracker,
                    title: "このステップの手順（全 \(step.userMoves.count) 手）",
                    accentColor: AppTheme.color(for: step.stage)
                )
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Right Column (White-Bottom 3D Cube)

    private var guideCubeColumn: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .topTrailing) {
                // Uses identical orientation & gyro behavior as Timer & Solve
                CubeSceneView(
                    cubeState: vm.cubeState,
                    lastAnimatedMove: vm.lastAnimatedMove,
                    gyroStream: vm.gyroStream,
                    gyroEnabled: vm.gyroEnabled && vm.bluetooth.gyroActive,
                    calibrationTrigger: vm.gyroCalibrationTrigger
                )
                .frame(height: 310)
                .background(
                    RadialGradient(
                        colors: [Color.accentColor.opacity(0.14), Color.black.opacity(0.28)],
                        center: .center,
                        startRadius: 20,
                        endRadius: 200
                    ),
                    in: RoundedRectangle(cornerRadius: 14)
                )

                VStack(alignment: .trailing, spacing: 6) {
                    if vm.bluetooth.gyroActive {
                        Label("ジャイロ受信中", systemImage: "gyroscope")
                            .font(.caption2.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .foregroundStyle(.green)
                    }

                    if vm.guideIsScrambling, let next = vm.guideScrambleTracker.nextExpectedMove {
                        Text(next.notation)
                            .font(.system(size: 24, weight: .black, design: .monospaced))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                (vm.guideScrambleTracker.hasMistake ? Color.red : Color.blue).opacity(0.9),
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .foregroundStyle(.white)
                    } else if let tracker = vm.guideStepTracker, let next = tracker.nextExpectedMove, !vm.guidePlan.isSolved {
                        Text(next.notation)
                            .font(.system(size: 24, weight: .black, design: .monospaced))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                (tracker.hasMistake ? Color.red : AppTheme.color(for: vm.guidePlan.activeStage)).opacity(0.9),
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                            .foregroundStyle(.white)
                    }
                }
                .padding(12)
            }

            HStack(spacing: 8) {
                Toggle(isOn: $vm.gyroEnabled) {
                    Label("ジャイロ連動", systemImage: "gyroscope")
                        .font(.caption)
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                Spacer()

                Button {
                    vm.calibrateGyro()
                } label: {
                    Label("正面リセット", systemImage: "scope")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if vm.bluetooth.status.isConnected {
                    Button {
                        vm.bluetooth.requestSyncFacelets()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 4)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Full Remaining Roadmap

    private var roadmapCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("完成までのCFOP手順一覧（残り \(vm.guidePlan.allRemainingSteps.count) ステップ）", systemImage: "list.number")
                    .font(.headline)
                Spacer()
                let totalMoves = vm.guidePlan.allRemainingSteps.reduce(0) { $0 + $1.userMoves.count }
                Text("合計 \(totalMoves) 手")
                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            ForEach(Array(vm.guidePlan.allRemainingSteps.enumerated()), id: \.element.id) { idx, step in
                let isCurrent = (idx == 0)
                HStack(alignment: .top, spacing: 10) {
                    Text(step.stage.rawValue)
                        .font(.caption2.bold())
                        .frame(width: 48)
                        .padding(.vertical, 3)
                        .background(AppTheme.color(for: step.stage).opacity(0.2), in: RoundedRectangle(cornerRadius: 5))
                        .foregroundStyle(AppTheme.color(for: step.stage))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(step.title)
                                .font(.subheadline.weight(isCurrent ? .bold : .medium))
                            if let name = step.caseName {
                                Text("— \(name)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(step.rotationPrompt != nil
                            ? "[\(step.rotationPrompt!)]  \(CubeMove.formatSequence(step.userMoves))"
                            : CubeMove.formatSequence(step.userMoves))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(isCurrent ? .primary : .secondary)
                    }

                    Spacer()

                    Text("\(step.userMoves.count)手")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(isCurrent ? AppTheme.color(for: step.stage).opacity(0.10) : Color.secondary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(isCurrent ? AppTheme.color(for: step.stage).opacity(0.5) : Color.clear, lineWidth: 1)
                )
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - White-Bottom Virtual Move Pad

    private var whiteBottomVirtualPad: some View {
        let yRot = vm.activeGuideYRot
        let userFaces: [CubeFace] = [.u, .r, .f, .d, .l, .b]
        return VStack(alignment: .leading, spacing: 6) {
            Text("仮想キューブ操作（現在の正面＝\(WhiteBottomMapper.frontColorName(yRot: yRot))基準・未接続時のテスト用）")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(userFaces, id: \.self) { face in
                    let ganFace = WhiteBottomMapper.physicalGanFace(forViewFace: face, yRot: yRot)
                    let colorLabel = WhiteBottomMapper.japaneseColorShort(forGanFace: ganFace)
                    VStack(spacing: 4) {
                        Text(colorLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Button(CubeMove(face: face, amount: .cw).notation) {
                            vm.applyGuideUserMove(CubeMove(face: face, amount: .cw))
                        }
                        .buttonStyle(.bordered)
                        .font(.system(.caption, design: .monospaced).bold())

                        Button(CubeMove(face: face, amount: .ccw).notation) {
                            vm.applyGuideUserMove(CubeMove(face: face, amount: .ccw))
                        }
                        .buttonStyle(.bordered)
                        .font(.system(.caption, design: .monospaced).bold())
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Helpers

    private func moveJapaneseInstruction(_ move: CubeMove) -> String {
        let faceLabel = WhiteBottomMapper.japaneseFaceHint(for: move.face, yRot: vm.activeGuideYRot)
        let dirLabel: String
        switch move.amount {
        case .cw: dirLabel = "時計回り（90°）"
        case .ccw: dirLabel = "反時計回り（90°）"
        case .double: dirLabel = "180°（2回まわす）"
        }
        return "\(faceLabel) を \(dirLabel)"
    }

    private enum StageVisual {
        case pending, active, completed

        var icon: String {
            switch self {
            case .pending: return "circle"
            case .active: return "arrow.right.circle.fill"
            case .completed: return "checkmark.circle.fill"
            }
        }

        func bgColor(stage: CFOPStage) -> Color {
            switch self {
            case .pending: return Color.secondary.opacity(0.10)
            case .active: return AppTheme.color(for: stage).opacity(0.24)
            case .completed: return AppTheme.color(for: stage).opacity(0.15)
            }
        }

        func fgColor(stage: CFOPStage) -> Color {
            switch self {
            case .pending: return .secondary
            case .active: return AppTheme.color(for: stage)
            case .completed: return AppTheme.color(for: stage)
            }
        }
    }

    private func visualStageState(_ stage: CFOPStage) -> StageVisual {
        if vm.guidePlan.isSolved { return .completed }
        let order: [CFOPStage] = [.cross, .f2l, .oll, .pll]
        guard let curIdx = order.firstIndex(of: vm.guidePlan.activeStage),
              let idx = order.firstIndex(of: stage) else { return .pending }
        if idx < curIdx { return .completed }
        if idx == curIdx { return .active }
        return .pending
    }
}

/// 2D Top-Layer view specifically colored for White-Bottom orientation (U = Yellow, F = Green, R = Orange, L = Red, B = Blue).
private struct WhiteBottomTopLayerView: View {
    let userState: CubeState
    let yRot: Int
    let size: CGFloat

    var body: some View {
        let cell = size * 0.24
        let strip = size * 0.09
        let gap = size * 0.03

        VStack(spacing: gap) {
            HStack(spacing: gap) {
                Color.clear.frame(width: strip, height: strip)
                sticker(userState.facelets[47], w: cell, h: strip)
                sticker(userState.facelets[46], w: cell, h: strip)
                sticker(userState.facelets[45], w: cell, h: strip)
                Color.clear.frame(width: strip, height: strip)
            }
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: gap) {
                    sticker(userState.facelets[36 + row], w: strip, h: cell)
                    ForEach(0..<3, id: \.self) { col in
                        sticker(userState.facelets[row * 3 + col], w: cell, h: cell)
                    }
                    sticker(userState.facelets[11 - row], w: strip, h: cell)
                }
            }
            HStack(spacing: gap) {
                Color.clear.frame(width: strip, height: strip)
                sticker(userState.facelets[18], w: cell, h: strip)
                sticker(userState.facelets[19], w: cell, h: strip)
                sticker(userState.facelets[20], w: cell, h: strip)
                Color.clear.frame(width: strip, height: strip)
            }
        }
        .padding(4)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private func sticker(_ userFace: CubeFace, w: CGFloat, h: CGFloat) -> some View {
        let physicalFace = WhiteBottomMapper.physicalGanFace(forViewFace: userFace, yRot: yRot)
        return RoundedRectangle(cornerRadius: max(1.5, min(w, h) * 0.18))
            .fill(AppTheme.color(for: physicalFace))
            .frame(width: w, height: h)
            .overlay(
                RoundedRectangle(cornerRadius: max(1.5, min(w, h) * 0.18))
                    .stroke(Color.black.opacity(0.35), lineWidth: 0.6)
            )
    }
}
