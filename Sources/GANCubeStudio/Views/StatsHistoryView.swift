import SwiftUI
import Charts
import UniformTypeIdentifiers

public struct CSVExportDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    public var text: String

    public init(text: String = "") {
        self.text = text
    }

    public init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let str = String(data: data, encoding: .utf8) {
            text = str
        } else {
            text = ""
        }
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

public struct StatsHistoryView: View {
    @ObservedObject public var vm: AppViewModel

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var chronologicalSolves: [SolveRecord] {
        Array(vm.store.solves.reversed())
    }

    private var selectedSolve: SolveRecord? {
        if let id = vm.selectedStatsSolveId {
            return vm.store.solves.first { $0.id == id }
        }
        return vm.store.solves.first
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // KPI Cards
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    kpiCard("ソルブ回数", value: "\(vm.store.solves.count)", icon: "number", color: .blue)
                    kpiCard("自己ベスト", value: SolveStatistics.bestSingle(solves: vm.store.solves).map(SolveStatistics.formatTimePrecise) ?? "—", icon: "crown.fill", color: .orange)
                    kpiCard("現在 Ao5", value: SolveStatistics.averageOf(5, solves: vm.store.solves).map(SolveStatistics.formatTime) ?? "—", icon: "5.circle.fill", color: .green)
                    kpiCard("現在 Ao12", value: SolveStatistics.averageOf(12, solves: vm.store.solves).map(SolveStatistics.formatTime) ?? "—", icon: "12.circle.fill", color: .purple)
                    kpiCard("平均タイム", value: SolveStatistics.meanDuration(solves: vm.store.solves).map(SolveStatistics.formatTime) ?? "—", icon: "timer", color: .cyan)
                    kpiCard("平均 TPS", value: vm.store.solves.isEmpty ? "—" : String(format: "%.2f", SolveStatistics.meanTPS(solves: vm.store.solves)), icon: "bolt.fill", color: .pink)
                }

                if vm.store.solves.isEmpty {
                    ContentUnavailableView(
                        "ソルブ記録がまだありません",
                        systemImage: "chart.line.uptrend.xyaxis",
                        description: Text("タイマータブでGAN i4 Maglev（または仮想キューブ）を使ってソルブを完了すると、タイム推移グラフやCFOP分析が表示されます。")
                    )
                    .frame(height: 260)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                } else {
                    // Adaptive Charts Row (side-by-side on Mac / iPad landscape, stacked on iPad portrait)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 16) {
                            timeTrendChart
                                .frame(minWidth: 420, maxWidth: .infinity)
                            cfopAverageChart
                                .frame(width: 340)
                        }
                        VStack(spacing: 16) {
                            timeTrendChart
                            cfopAverageChart
                        }
                    }

                    // Selected Solve Detailed CFOP Inspector
                    if let solve = selectedSolve {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("選択中のソルブ詳細")
                                    .font(.headline)
                                Text(solve.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("スクランブル: \(CubeMove.formatSequence(solve.scramble))")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            CFOPBreakdownCard(solve: solve, isPB: solve.durationMs == SolveStatistics.bestSingle(solves: vm.store.solves))
                        }
                    }

                    // Solve History Table
                    solveHistoryList
                }
            }
            .padding(20)
        }
        .navigationTitle("統計 & 履歴")
        .toolbar {
            ToolbarItemGroup {
                Button {
                    vm.showCSVExporter = true
                } label: {
                    Label("CSVエクスポート", systemImage: "square.and.arrow.up")
                }
                .disabled(vm.store.solves.isEmpty)

                Button(role: .destructive) {
                    vm.showClearSolvesConfirm = true
                } label: {
                    Label("履歴クリア", systemImage: "trash")
                }
                .disabled(vm.store.solves.isEmpty)
            }
        }
        .fileExporter(
            isPresented: $vm.showCSVExporter,
            document: CSVExportDocument(text: vm.store.exportSolvesCSV()),
            contentType: .commaSeparatedText,
            defaultFilename: "gan_cube_solves.csv"
        ) { _ in }
        .confirmationDialog("すべてのソルブ履歴を削除しますか？", isPresented: $vm.showClearSolvesConfirm) {
            Button("すべて削除", role: .destructive) {
                vm.store.clearAllSolves()
                vm.selectedStatsSolveId = nil
            }
            Button("キャンセル", role: .cancel) {}
        }
    }

    // MARK: - Charts

    private struct TrendPoint: Identifiable {
        let id: Int
        let index: Int
        let singleSec: Double
        let ao5Sec: Double?
    }

    private var trendPoints: [TrendPoint] {
        let list = chronologicalSolves
        return list.enumerated().map { idx, solve in
            var ao5: Double? = nil
            if idx >= 4 {
                let slice = Array(list[(idx - 4)...idx].reversed())
                if let avg = SolveStatistics.averageOf(5, solves: slice) {
                    ao5 = Double(avg) / 1000.0
                }
            }
            return TrendPoint(id: idx, index: idx + 1, singleSec: solve.durationSeconds, ao5Sec: ao5)
        }
    }

    private var timeTrendChart: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("タイム推移（単発 & Ao5）", systemImage: "chart.xyaxis.line")
                    .font(.headline)
                Spacer()
                HStack(spacing: 12) {
                    Label("Single", systemImage: "circle.fill").font(.caption).foregroundStyle(.blue)
                    Label("Ao5", systemImage: "line.diagonal").font(.caption).foregroundStyle(.orange)
                }
            }

            Chart(trendPoints) { pt in
                LineMark(
                    x: .value("回数", pt.index),
                    y: .value("秒", pt.singleSec)
                )
                .foregroundStyle(.blue.opacity(0.75))
                .interpolationMethod(.catmullRom)

                PointMark(
                    x: .value("回数", pt.index),
                    y: .value("秒", pt.singleSec)
                )
                .foregroundStyle(.blue)
                .symbolSize(24)

                if let ao5 = pt.ao5Sec {
                    LineMark(
                        x: .value("回数", pt.index),
                        y: .value("Ao5", ao5),
                        series: .value("Series", "Ao5")
                    )
                    .foregroundStyle(.orange)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                }
            }
            .chartYAxisLabel("秒")
            .chartXAxisLabel("ソルブ #")
            .frame(height: 220)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private struct StageAvgPoint: Identifiable {
        let id: String
        let stage: CFOPStage
        let avgSeconds: Double
        let percent: Double
    }

    private var stageAvgPoints: [StageAvgPoint] {
        let avgs = CFOPStage.allCases.map { ($0, SolveStatistics.meanStageDurationMs($0, solves: vm.store.solves) / 1000.0) }
        let total = max(0.001, avgs.reduce(0) { $0 + $1.1 })
        return avgs.map { StageAvgPoint(id: $0.0.rawValue, stage: $0.0, avgSeconds: $0.1, percent: ($0.1 / total) * 100.0) }
    }

    private var cfopAverageChart: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("CFOP 平均配分", systemImage: "chart.bar.fill")
                .font(.headline)

            Chart(stageAvgPoints) { pt in
                BarMark(
                    x: .value("平均秒", pt.avgSeconds),
                    y: .value("ステップ", pt.stage.rawValue)
                )
                .foregroundStyle(AppTheme.color(for: pt.stage))
                .cornerRadius(6)
                .annotation(position: .trailing) {
                    Text(String(format: "%.2fs (%.0f%%)", pt.avgSeconds, pt.percent))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .chartXAxis(.hidden)
            .frame(height: 220)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var solveHistoryList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ソルブ履歴一覧（タップ/クリックでCFOP詳細を表示）")
                .font(.headline)

            ForEach(Array(vm.store.solves.enumerated()), id: \.element.id) { idx, solve in
                let solveNumber = vm.store.solves.count - idx
                let isSelected = (selectedSolve?.id == solve.id)
                HStack(spacing: 12) {
                    Text("#\(solveNumber)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .leading)

                    Text(SolveStatistics.formatTimePrecise(ms: solve.durationMs) + "s")
                        .font(.system(.headline, design: .monospaced).bold())
                        .frame(width: 82, alignment: .leading)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(solve.cfop.stages) { st in
                                Text("\(st.stage.rawValue) \(String(format: "%.1f", st.durationSeconds))")
                                    .font(.system(.caption2, design: .monospaced))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(AppTheme.color(for: st.stage).opacity(0.16), in: RoundedRectangle(cornerRadius: 4))
                                    .foregroundStyle(AppTheme.color(for: st.stage))
                            }
                        }
                    }

                    Text("\(solve.moveCount)手")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(String(format: "%.2f TPS", solve.tps))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.green)

                    Button {
                        vm.store.deleteSolve(id: solve.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.06))
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    vm.selectedStatsSolveId = solve.id
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func kpiCard(_ title: String, value: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
