import SwiftUI

public struct AlgorithmDrillView: View {
    @ObservedObject public var vm: AppViewModel

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var filteredAlgorithms: [CubeAlgorithm] {
        let base = AlgorithmLibrary.algorithms(for: vm.selectedDrillCategory)
        if vm.drillSearchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return base
        }
        return base.filter {
            $0.name.localizedCaseInsensitiveContains(vm.drillSearchText) ||
            $0.group.localizedCaseInsensitiveContains(vm.drillSearchText) ||
            $0.notation.localizedCaseInsensitiveContains(vm.drillSearchText)
        }
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                catalogColumn
                    .frame(width: 295)
                Divider()
                drillStageScrollView
                    .frame(minWidth: 500, maxWidth: .infinity)
            }

            VStack(spacing: 0) {
                catalogColumn
                    .frame(height: 230)
                Divider()
                drillStageScrollView
            }
        }
        .navigationTitle("手順ドリル (OLL / PLL / F2L)")
    }

    private var catalogColumn: some View {
        VStack(spacing: 10) {
            Picker("カテゴリ", selection: $vm.selectedDrillCategory) {
                ForEach(AlgorithmCategory.allCases) { cat in
                    Text(cat.rawValue).tag(cat)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: vm.selectedDrillCategory) { _, newCat in
                if let first = AlgorithmLibrary.algorithms(for: newCat).first {
                    vm.selectAlgorithm(first)
                }
            }

            TextField("手順名・グループで検索", text: $vm.drillSearchText)
                .textFieldStyle(.roundedBorder)

            List(filteredAlgorithms) { alg in
                let isSelected = (alg.id == vm.selectedAlgorithm.id)
                HStack(spacing: 10) {
                    TopLayerPatternView(state: alg.caseState, size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(alg.name)
                            .font(.subheadline.weight(.semibold))
                        Text(alg.group)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Text("\(alg.moves.count)手")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if let pb = vm.store.bestDrillTimeMs(for: alg.id) {
                                Text("PB \(SolveStatistics.formatTime(ms: pb))s")
                                    .font(.system(.caption2, design: .monospaced).bold())
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    vm.selectAlgorithm(alg)
                }
            }
            .listStyle(.inset)
        }
        .padding(12)
    }

    private var drillStageScrollView: some View {
        ScrollView {
                VStack(spacing: 16) {
                    // Adaptive Header & Mode controls
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .center, spacing: 12) {
                            drillHeaderInfo
                            Spacer()
                            drillHeaderControls
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            drillHeaderInfo
                            drillHeaderControls
                        }
                    }
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))

                    // Live Move Tracker (Setup or Execution)
                    if vm.drillPhase == .setup, let setup = vm.drillSetupTracker {
                        MoveTrackerBarView(
                            tracker: setup,
                            title: "ステップ1: ケースのセットアップ手順（逆手順で盤面を作る）",
                            accentColor: .orange
                        )
                    } else {
                        MoveTrackerBarView(
                            tracker: vm.drillExecTracker,
                            title: vm.drillPhase == .completed
                                ? "クリア！そのまま1手目を回すと次の反復が始まります"
                                : "手順を実行してください（1手目で自動計測スタート）",
                            accentColor: .green
                        )
                    }

                    // Adaptive Stopwatch + 3D Cube
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 16) {
                            drillStopwatchCard
                                .frame(minWidth: 340, maxWidth: .infinity)
                            drillCubeCard
                                .frame(width: 280, height: 280)
                        }
                        VStack(spacing: 16) {
                            drillCubeCard
                                .frame(height: 260)
                            drillStopwatchCard
                        }
                    }
                }
                .padding(20)
            }
    }

    private var drillHeaderInfo: some View {
        HStack(alignment: .center, spacing: 12) {
            TopLayerPatternView(state: vm.selectedAlgorithm.caseState, size: 78)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(vm.selectedAlgorithm.name)
                        .font(.title2.bold())
                    Text(vm.selectedAlgorithm.group)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                }
                Text(vm.selectedAlgorithm.tip)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("標準手順: \(vm.selectedAlgorithm.notation)")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var drillHeaderControls: some View {
        VStack(alignment: .trailing, spacing: 8) {
            Picker("練習モード", selection: $vm.drillMode) {
                ForEach(DrillMode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 300)
            .onChange(of: vm.drillMode) { _, _ in
                vm.resetDrill()
            }

            HStack(spacing: 10) {
                Toggle("連続ランダム", isOn: $vm.drillAutoRandom)
                    .font(.caption)
                Button {
                    vm.pickRandomAlgorithmInCategory()
                } label: {
                    Label("ランダム選択", systemImage: "dice")
                }
                .buttonStyle(.bordered)
                Button {
                    vm.resetDrill()
                } label: {
                    Label("リトライ", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var drillCubeCard: some View {
        CubeSceneView(
            cubeState: vm.cubeState,
            lastAnimatedMove: vm.lastAnimatedMove,
            gyroStream: vm.gyroStream,
            gyroEnabled: vm.gyroEnabled && vm.bluetooth.gyroActive,
            calibrationTrigger: vm.gyroCalibrationTrigger
        )
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 14))
    }

    private var drillStopwatchCard: some View {
        VStack(spacing: 14) {
            Text(SolveStatistics.formatTimePrecise(ms: vm.drillElapsedMs))
                .font(.system(size: 56, weight: .bold, design: .monospaced))
                .foregroundStyle(vm.drillPhase == .completed ? .green : .primary)

            HStack(spacing: 24) {
                let attempts = vm.store.attempts(for: vm.selectedAlgorithm.id)
                let best = attempts.map(\.durationMs).min()
                let avg5 = attempts.count >= 5
                    ? attempts.prefix(5).map(\.durationMs).reduce(0, +) / 5
                    : nil

                drillStat("今回 TPS", value: currentDrillTPS)
                drillStat("ミス回数", value: "\(vm.drillMistakes)")
                drillStat("自己ベスト", value: best.map { SolveStatistics.formatTimePrecise(ms: $0) } ?? "—")
                drillStat("直近5回平均", value: avg5.map { SolveStatistics.formatTimePrecise(ms: $0) } ?? "—")
            }

            if !vm.bluetooth.status.isConnected {
                VirtualMovePadView { move in
                    vm.applyIncomingMove(move)
                }
            }

            let recent = Array(vm.store.attempts(for: vm.selectedAlgorithm.id).prefix(6))
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("この手順の直近記録")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(recent) { att in
                        HStack {
                            Text(SolveStatistics.formatTimePrecise(ms: att.durationMs) + "s")
                                .font(.system(.subheadline, design: .monospaced).bold())
                            Text(String(format: "%.2f TPS", att.tps))
                                .font(.caption)
                                .foregroundStyle(.green)
                            if att.mistakes > 0 {
                                Text("ミス \(att.mistakes)")
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                            }
                            Spacer()
                            Text(att.date, style: .time)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var currentDrillTPS: String {
        guard vm.drillElapsedMs > 20 else { return "—" }
        let completedMoves = vm.drillPhase == .completed ? vm.selectedAlgorithm.moves.count : vm.drillExecTracker.currentIndex
        let tps = Double(completedMoves) / (Double(vm.drillElapsedMs) / 1000.0)
        return String(format: "%.2f", tps)
    }

    private func drillStat(_ title: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.headline, design: .monospaced))
        }
    }
}
