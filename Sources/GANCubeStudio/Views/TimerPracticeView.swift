import SwiftUI

public struct TimerPracticeView: View {
    @ObservedObject public var vm: AppViewModel

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 1. Scramble Guide Bar
                MoveTrackerBarView(
                    tracker: vm.scrambleTracker,
                    title: scrambleTitle,
                    accentColor: .blue
                )

                // 2. Adaptive Main Split: Timer/CFOP Left + 3D Cube Right (stacks cleanly in iPad Portrait)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        timerLeftColumn
                            .frame(minWidth: 420, maxWidth: .infinity)

                        cubeRightColumn
                            .frame(width: 340)
                    }

                    VStack(spacing: 16) {
                        cubeRightColumn
                        timerLeftColumn
                    }
                }

                // 3. Post-solve CFOP Breakdown Card (shown after completing a solve or showing latest solve)
                if let solve = vm.lastSolve {
                    CFOPBreakdownCard(solve: solve, isPB: vm.isNewPB && vm.timerPhase == .finished)
                }
            }
            .padding(20)
        }
        .navigationTitle("タイマー & ソルブ")
    }

    private var scrambleTitle: String {
        switch vm.timerPhase {
        case .scrambling: return "スクランブルガイド（指示通りに回してください）"
        case .inspection: return "スクランブル完了 — キューブを回すと自動スタート"
        case .solving: return "ソルブ中"
        case .finished: return "今回のスクランブル"
        }
    }

    private var timerLeftColumn: some View {
        VStack(spacing: 16) {
            // Digital Timer Card
            VStack(spacing: 10) {
                HStack {
                    phaseBadge
                    Spacer()
                    if vm.timerPhase == .finished && vm.isNewPB {
                        Label("自己ベスト更新！", systemImage: "crown.fill")
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.yellow.opacity(0.22), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                }

                Text(timerDisplayString)
                    .font(.system(size: 76, weight: .bold, design: .monospaced))
                    .foregroundStyle(timerColor)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)

                // Live Metrics Row
                HStack(spacing: 24) {
                    metricItem(label: "手数", value: "\(CubeMove.simplify(vm.liveMoves.map(\.move)).count)")
                    metricItem(label: "TPS", value: String(format: "%.2f", liveTPS))
                    metricItem(label: "Cross面", value: vm.liveCrossFace.japaneseColorName)
                }
                .padding(.top, 4)

                Divider().padding(.vertical, 4)

                // Live CFOP Stage Strip
                HStack(spacing: 8) {
                    ForEach(CFOPStage.allCases) { stage in
                        let status = cfopStepState(stage)
                        HStack(spacing: 5) {
                            Image(systemName: status.icon)
                                .font(.caption)
                            Text(stage == .f2l && status == .active ? "F2L (\(vm.liveF2LPairs)/4)" : stage.rawValue)
                                .font(.caption.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(status.bgColor(stage: stage))
                        )
                        .foregroundStyle(status.fgColor(stage: stage))
                    }
                }

                // Controls
                HStack(spacing: 10) {
                    Button {
                        vm.generateNewScramble()
                    } label: {
                        Label("新規スクランブル", systemImage: "shuffle")
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("n", modifiers: .command)

                    if vm.timerPhase == .scrambling {
                        Button {
                            vm.skipScrambleToInspection()
                        } label: {
                            Label("スキップして開始", systemImage: "play.fill")
                        }
                        .buttonStyle(.bordered)
                    }

                    if !vm.bluetooth.status.isConnected && vm.timerPhase == .scrambling {
                        Button {
                            vm.applyScrambleVirtually()
                        } label: {
                            Label("仮想スクランブル適用", systemImage: "wand.and.stars")
                        }
                        .buttonStyle(.bordered)
                    }

                    Spacer()

                    Button {
                        vm.resetVirtualCubeSolved()
                    } label: {
                        Label("完成状態リセット", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 4)
            }
            .padding(18)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))

            // Quick Session Summary Row
            HStack(spacing: 12) {
                quickStatCard(
                    title: "Best",
                    value: SolveStatistics.bestSingle(solves: vm.store.solves).map(SolveStatistics.formatTime) ?? "—",
                    color: .orange
                )
                quickStatCard(
                    title: "Ao5",
                    value: SolveStatistics.averageOf(5, solves: vm.store.solves).map(SolveStatistics.formatTime) ?? "—",
                    color: .blue
                )
                quickStatCard(
                    title: "Ao12",
                    value: SolveStatistics.averageOf(12, solves: vm.store.solves).map(SolveStatistics.formatTime) ?? "—",
                    color: .purple
                )
                quickStatCard(
                    title: "Avg TPS",
                    value: vm.store.solves.isEmpty ? "—" : String(format: "%.2f", SolveStatistics.meanTPS(solves: vm.store.solves)),
                    color: .green
                )
            }

            if !vm.bluetooth.status.isConnected {
                VirtualMovePadView { move in
                    vm.applyIncomingMove(move)
                }
            }
        }
    }

    private var cubeRightColumn: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .topTrailing) {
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
                    if let next = vm.scrambleTracker.nextExpectedMove, vm.timerPhase == .scrambling {
                        Text(next.notation)
                            .font(.system(size: 22, weight: .black, design: .monospaced))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                (vm.scrambleTracker.hasMistake ? Color.red : Color.blue).opacity(0.88),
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
                    .help("キューブの配色状態を強制同期")
                }
            }
            .padding(.horizontal, 4)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Helpers

    private var timerDisplayString: String {
        switch vm.timerPhase {
        case .scrambling:
            return "0.00"
        case .inspection:
            return String(format: "%.1fs", vm.inspectionElapsedSec)
        case .solving:
            return SolveStatistics.formatTime(ms: vm.elapsedMs)
        case .finished:
            return SolveStatistics.formatTimePrecise(ms: vm.elapsedMs)
        }
    }

    private var timerColor: Color {
        switch vm.timerPhase {
        case .scrambling: return .secondary
        case .inspection: return vm.inspectionElapsedSec > 15.0 ? .red : .orange
        case .solving: return .primary
        case .finished: return .green
        }
    }

    private var liveTPS: Double {
        let count = CubeMove.simplify(vm.liveMoves.map(\.move)).count
        guard vm.elapsedMs > 50 else { return 0 }
        return Double(count) / (Double(vm.elapsedMs) / 1000.0)
    }

    private var phaseBadge: some View {
        Text(vm.timerPhase.label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(timerColor.opacity(0.16), in: Capsule())
            .foregroundStyle(timerColor)
    }

    private func metricItem(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.headline, design: .monospaced))
        }
    }

    private func quickStatCard(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private enum StepVisualState {
        case pending, active, completed

        var icon: String {
            switch self {
            case .pending: return "circle"
            case .active: return "record.circle"
            case .completed: return "checkmark.circle.fill"
            }
        }

        func bgColor(stage: CFOPStage) -> Color {
            switch self {
            case .pending: return Color.secondary.opacity(0.10)
            case .active: return AppTheme.color(for: stage).opacity(0.24)
            case .completed: return AppTheme.color(for: stage).opacity(0.16)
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

    private func cfopStepState(_ stage: CFOPStage) -> StepVisualState {
        if vm.timerPhase == .finished { return .completed }
        if vm.timerPhase == .scrambling { return .pending }
        let order: [CFOPStage] = [.cross, .f2l, .oll, .pll]
        guard let curIdx = order.firstIndex(of: vm.liveStage),
              let idx = order.firstIndex(of: stage) else { return .pending }
        if idx < curIdx { return .completed }
        if idx == curIdx { return .active }
        return .pending
    }
}

public struct CFOPBreakdownCard: View {
    public let solve: SolveRecord
    public let isPB: Bool

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("CFOPステップ分析", systemImage: "chart.bar.xaxis")
                    .font(.headline)
                Text("Cross: \(solve.cfop.crossFace.japaneseColorName)")
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.14), in: Capsule())
                Spacer()
                Text("合計 \(SolveStatistics.formatTimePrecise(ms: solve.durationMs)) / \(solve.moveCount)手 / \(String(format: "%.2f", solve.tps)) TPS")
                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                    .foregroundStyle(isPB ? .orange : .primary)
            }

            // Proportional stacked bar
            GeometryReader { geo in
                let total = max(1.0, Double(solve.durationMs))
                HStack(spacing: 2) {
                    ForEach(solve.cfop.stages) { st in
                        let frac = max(0.02, Double(st.durationMs) / total)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(AppTheme.color(for: st.stage))
                            .frame(width: max(8, geo.size.width * frac - 2))
                    }
                }
            }
            .frame(height: 14)

            // Adaptive 4-column (Mac/iPad landscape) or 2x2 (iPad portrait) breakdown
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 10)], spacing: 10) {
                ForEach(solve.cfop.stages) { st in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Circle()
                                .fill(AppTheme.color(for: st.stage))
                                .frame(width: 8, height: 8)
                            Text(st.stage.rawValue)
                                .font(.subheadline.bold())
                            Spacer()
                            Text(String(format: "%.2fs", st.durationSeconds))
                                .font(.system(.subheadline, design: .monospaced).bold())
                        }
                        HStack {
                            Text("\(st.moveCount) 手")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.1f TPS", st.tps))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(st.moves.isEmpty ? "スキップ" : CubeMove.formatSequence(st.moves))
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.color(for: st.stage).opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}
