import Foundation

public struct SolveRecord: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let date: Date
    public let durationMs: Int64
    public let scramble: [CubeMove]
    public let moves: [TimestampedMove]
    public let cfop: CFOPAnalysis
    public let deviceName: String

    public var durationSeconds: Double {
        Double(durationMs) / 1000.0
    }

    public var tps: Double {
        cfop.totalTPS
    }

    public var moveCount: Int {
        cfop.totalMoves
    }

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        durationMs: Int64,
        scramble: [CubeMove],
        moves: [TimestampedMove],
        cfop: CFOPAnalysis,
        deviceName: String
    ) {
        self.id = id
        self.date = date
        self.durationMs = durationMs
        self.scramble = scramble
        self.moves = moves
        self.cfop = cfop
        self.deviceName = deviceName
    }
}

public struct DrillAttempt: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let algorithmId: String
    public let date: Date
    public let durationMs: Int64
    public let moveCount: Int
    public let mistakes: Int

    public var durationSeconds: Double { Double(durationMs) / 1000.0 }
    public var tps: Double {
        guard durationMs > 0 else { return 0 }
        return Double(moveCount) / (Double(durationMs) / 1000.0)
    }

    public init(
        id: UUID = UUID(),
        algorithmId: String,
        date: Date = Date(),
        durationMs: Int64,
        moveCount: Int,
        mistakes: Int
    ) {
        self.id = id
        self.algorithmId = algorithmId
        self.date = date
        self.durationMs = durationMs
        self.moveCount = moveCount
        self.mistakes = mistakes
    }
}

/// Statistics helpers (WCA Ao5 / Ao12 / Best / Mean / CFOP averages).
public enum SolveStatistics {
    public static func formatTime(ms: Int64) -> String {
        let totalSeconds = Double(max(0, ms)) / 1000.0
        if totalSeconds >= 60.0 {
            let mins = Int(totalSeconds) / 60
            let secs = totalSeconds - Double(mins * 60)
            return String(format: "%d:%05.2f", mins, secs)
        } else {
            return String(format: "%.2f", totalSeconds)
        }
    }

    public static func formatTimePrecise(ms: Int64) -> String {
        let totalSeconds = Double(max(0, ms)) / 1000.0
        if totalSeconds >= 60.0 {
            let mins = Int(totalSeconds) / 60
            let secs = totalSeconds - Double(mins * 60)
            return String(format: "%d:%06.3f", mins, secs)
        } else {
            return String(format: "%.3f", totalSeconds)
        }
    }

    /// WCA trimmed average of N (drops fastest 1 and slowest 1 when N >= 5).
    /// Expects `solves` sorted newest-first; takes first `n` solves.
    public static func averageOf(_ n: Int, solves: [SolveRecord]) -> Int64? {
        guard solves.count >= n, n >= 3 else { return nil }
        let window = solves.prefix(n).map(\.durationMs).sorted()
        let trimmed = window.dropFirst().dropLast()
        guard !trimmed.isEmpty else { return nil }
        let sum = trimmed.reduce(Int64(0), +)
        return sum / Int64(trimmed.count)
    }

    public static func bestSingle(solves: [SolveRecord]) -> Int64? {
        solves.map(\.durationMs).min()
    }

    public static func bestAverageOf(_ n: Int, solves: [SolveRecord]) -> Int64? {
        guard solves.count >= n else { return nil }
        var best: Int64? = nil
        for start in 0...(solves.count - n) {
            let slice = Array(solves[start..<(start + n)])
            if let avg = averageOf(n, solves: slice) {
                if best == nil || avg < best! { best = avg }
            }
        }
        return best
    }

    public static func meanDuration(solves: [SolveRecord]) -> Int64? {
        guard !solves.isEmpty else { return nil }
        return solves.map(\.durationMs).reduce(0, +) / Int64(solves.count)
    }

    public static func meanTPS(solves: [SolveRecord]) -> Double {
        guard !solves.isEmpty else { return 0 }
        return solves.map(\.tps).reduce(0, +) / Double(solves.count)
    }

    public static func meanStageDurationMs(_ stage: CFOPStage, solves: [SolveRecord]) -> Double {
        let values = solves.compactMap { $0.cfop.stage(stage)?.durationMs }
        guard !values.isEmpty else { return 0 }
        return Double(values.reduce(0, +)) / Double(values.count)
    }
}

@MainActor
public final class SolveStore: ObservableObject {
    @Published public private(set) var solves: [SolveRecord] = []
    @Published public private(set) var drillAttempts: [DrillAttempt] = []

    private let solvesURL: URL
    private let drillsURL: URL

    public init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("GANCubeStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.solvesURL = dir.appendingPathComponent("solves.json")
        self.drillsURL = dir.appendingPathComponent("drills.json")
        load()
    }

    public func addSolve(_ record: SolveRecord) {
        solves.insert(record, at: 0)
        saveSolves()
    }

    public func deleteSolve(id: UUID) {
        solves.removeAll { $0.id == id }
        saveSolves()
    }

    public func clearAllSolves() {
        solves.removeAll()
        saveSolves()
    }

    public func addDrillAttempt(_ attempt: DrillAttempt) {
        drillAttempts.insert(attempt, at: 0)
        saveDrills()
    }

    public func attempts(for algorithmId: String) -> [DrillAttempt] {
        drillAttempts.filter { $0.algorithmId == algorithmId }
    }

    public func bestDrillTimeMs(for algorithmId: String) -> Int64? {
        attempts(for: algorithmId).map(\.durationMs).min()
    }

    public func exportSolvesCSV() -> String {
        var lines = ["Date,Time(s),Moves,TPS,Cross(s),F2L(s),OLL(s),PLL(s),CrossFace,Scramble,Device"]
        let iso = ISO8601DateFormatter()
        for s in solves {
            let c = Double(s.cfop.stage(.cross)?.durationMs ?? 0) / 1000.0
            let f = Double(s.cfop.stage(.f2l)?.durationMs ?? 0) / 1000.0
            let o = Double(s.cfop.stage(.oll)?.durationMs ?? 0) / 1000.0
            let p = Double(s.cfop.stage(.pll)?.durationMs ?? 0) / 1000.0
            let scrambleStr = CubeMove.formatSequence(s.scramble)
            lines.append(String(
                format: "%@,%.3f,%d,%.2f,%.3f,%.3f,%.3f,%.3f,%@,\"%@\",\"%@\"",
                iso.string(from: s.date), s.durationSeconds, s.moveCount, s.tps,
                c, f, o, p, String(s.cfop.crossFace.symbol), scrambleStr, s.deviceName
            ))
        }
        return lines.joined(separator: "\n")
    }

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: solvesURL),
           let decoded = try? decoder.decode([SolveRecord].self, from: data) {
            solves = decoded
        }
        if let data = try? Data(contentsOf: drillsURL),
           let decoded = try? decoder.decode([DrillAttempt].self, from: data) {
            drillAttempts = decoded
        }
    }

    private func saveSolves() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(solves) {
            try? data.write(to: solvesURL, options: .atomic)
        }
    }

    private func saveDrills() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(drillAttempts) {
            try? data.write(to: drillsURL, options: .atomic)
        }
    }
}
