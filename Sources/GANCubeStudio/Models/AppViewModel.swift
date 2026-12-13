import Foundation
import Combine
import SwiftUI

public enum AppTab: String, CaseIterable, Identifiable {
    case timer = "タイマー & ソルブ"
    case guide = "ガイドモード (白下CFOP)"
    case drills = "手順ドリル"
    case stats = "統計 & 履歴"
    case device = "デバイス設定"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .timer: return "timer"
        case .guide: return "graduationcap.fill"
        case .drills: return "square.grid.3x3.topleft.filled"
        case .stats: return "chart.xyaxis.line"
        case .device: return "dot.radiowaves.left.and.right"
        }
    }
}

public enum TimerPhase: Equatable {
    case scrambling
    case inspection
    case solving
    case finished

    public var label: String {
        switch self {
        case .scrambling: return "スクランブル中"
        case .inspection: return "インスペクション（1手目で自動スタート）"
        case .solving: return "計測中"
        case .finished: return "完成！"
        }
    }
}

public enum DrillMode: String, CaseIterable, Identifiable {
    case direct = "手順スピード練習"
    case withSetup = "セットアップ付き実践"

    public var id: String { rawValue }
}

public enum DrillPhase: Equatable {
    case setup
    case ready
    case executing
    case completed
}

@MainActor
public final class AppViewModel: ObservableObject {
    @Published public var selectedTab: AppTab = .timer

    // Core services
    public let bluetooth = GanBluetoothManager()
    public let store = SolveStore()

    // Live Cube State & 3D animation trigger
    @Published public var cubeState: CubeState = .solved
    @Published public var lastAnimatedMove: (move: CubeMove, id: UUID)? = nil
    @Published public var gyroEnabled: Bool = true
    @Published public var gyroCalibrationTrigger: UUID = UUID()

    /// Direct 60Hz gyro stream for SceneKit (bypasses SwiftUI redraws to keep BLE + UI silky smooth)
    public var gyroStream: CurrentValueSubject<GanQuaternion, Never> {
        bluetooth.gyroSubject
    }

    // Timer & Scramble State
    @Published public var timerPhase: TimerPhase = .scrambling
    @Published public var scrambleTracker: ScrambleTracker
    @Published public var elapsedMs: Int64 = 0
    @Published public var inspectionElapsedSec: Double = 0
    @Published public var liveMoves: [TimestampedMove] = []
    @Published public var liveStage: CFOPStage = .cross
    @Published public var liveCrossFace: CubeFace = .u
    @Published public var liveF2LPairs: Int = 0
    @Published public var lastSolve: SolveRecord? = nil
    @Published public var isNewPB: Bool = false

    // Drill State
    @Published public var selectedDrillCategory: AlgorithmCategory = .pll
    @Published public var selectedAlgorithm: CubeAlgorithm = AlgorithmLibrary.pllAlgorithms[0]
    @Published public var drillMode: DrillMode = .direct
    @Published public var drillPhase: DrillPhase = .ready
    @Published public var drillSetupTracker: ScrambleTracker? = nil
    @Published public var drillExecTracker: ScrambleTracker
    @Published public var drillElapsedMs: Int64 = 0
    @Published public var drillMistakes: Int = 0
    @Published public var drillLastAttempt: DrillAttempt? = nil
    @Published public var drillAutoRandom: Bool = false

    // Guide Mode State (White-Bottom CFOP step-by-step trainer + built-in Scramble + y-rotations)
    @Published public var guidePlan: CFOPGuidePlan = CFOPGuideSolver.plan(forGanState: .solved)
    @Published public var guideStepTracker: ScrambleTracker? = nil
    @Published public var guideFrontYRot: Int = 0
    @Published public var guideIsScrambling: Bool = false
    @Published public var guideScrambleTracker: ScrambleTracker
    @Published public var guideShowFullRoadmap: Bool = true

    // View UI States (kept on ViewModel for compatibility with macOS 27 CLT without SwiftUIMacros)
    @Published public var drillSearchText: String = ""
    @Published public var selectedStatsSolveId: UUID? = nil
    @Published public var showClearSolvesConfirm: Bool = false
    @Published public var showCSVExporter: Bool = false
    @Published public var editingMACForCube: DiscoveredGanCube? = nil
    @Published public var manualMACInput: String = ""

    private var solveStartTime: Date?
    private var inspectionStartTime: Date?
    private var solveInitialState: CubeState = .solved
    private var drillStartTime: Date?
    private var displayTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    public init() {
        let initialScramble = ScrambleGenerator.generate()
        self.scrambleTracker = ScrambleTracker(targetMoves: initialScramble, startState: .solved)
        self.guideScrambleTracker = ScrambleTracker(targetMoves: ScrambleGenerator.generate(), startState: .solved)
        self.drillExecTracker = ScrambleTracker(targetMoves: AlgorithmLibrary.pllAlgorithms[0].moves, startState: .solved)

        // Forward nested ObservableObject changes cleanly
        bluetooth.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        store.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        bluetooth.eventSubject
            .receive(on: DispatchQueue.main)
            .sink { [weak self] event in
                self?.handleCubeEvent(event)
            }
            .store(in: &cancellables)

        startDisplayLoop()
    }

    deinit {
        displayTimer?.invalidate()
    }

    private func startDisplayLoop() {
        displayTimer?.invalidate()
        displayTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickTimers()
            }
        }
    }

    private func tickTimers() {
        if timerPhase == .solving, let start = solveStartTime {
            elapsedMs = Int64(Date().timeIntervalSince(start) * 1000.0)
        } else if timerPhase == .inspection, let start = inspectionStartTime {
            inspectionElapsedSec = Date().timeIntervalSince(start)
        }

        if drillPhase == .executing, let start = drillStartTime {
            drillElapsedMs = Int64(Date().timeIntervalSince(start) * 1000.0)
        }
    }

    // MARK: - Cube Event Handling

    private func handleCubeEvent(_ event: GanCubeEvent) {
        switch event {
        case .facelets(let payload):
            if let synced = CubeState(kociembaString: payload.facelets) {
                // Only hard-sync if we're not mid-solve (or on first sync) to avoid clobbering animation
                if timerPhase != .solving {
                    cubeState = synced
                    updateLiveCFOPStatus()
                    if selectedTab == .guide {
                        recomputeGuidePlan()
                    }
                }
            }

        case .move(let payload):
            if let move = CubeMove(notation: payload.move) {
                applyIncomingMove(move)
            }

        case .gyro, .battery, .hardware, .disconnect:
            break
        }
    }

    /// Processes a physical BLE move or a virtual keyboard/button move.
    public func applyIncomingMove(_ move: CubeMove) {
        cubeState.apply(move)
        lastAnimatedMove = (move: move, id: UUID())

        switch selectedTab {
        case .timer:
            handleTimerMove(move)
        case .guide:
            handleGuideMove(move)
        case .drills:
            handleDrillMove(move)
        case .stats, .device:
            updateLiveCFOPStatus()
        }
    }

    // MARK: - Timer Flow

    public func generateNewScramble() {
        let moves = ScrambleGenerator.generate()
        scrambleTracker = ScrambleTracker(targetMoves: moves, startState: cubeState)
        timerPhase = .scrambling
        elapsedMs = 0
        inspectionElapsedSec = 0
        liveMoves.removeAll()
        solveStartTime = nil
        inspectionStartTime = nil
        isNewPB = false
        updateLiveCFOPStatus()
    }

    public func skipScrambleToInspection() {
        timerPhase = .inspection
        inspectionStartTime = Date()
        inspectionElapsedSec = 0
        elapsedMs = 0
        liveMoves.removeAll()
        solveInitialState = cubeState
        updateLiveCFOPStatus()
    }

    public func applyScrambleVirtually() {
        guard !bluetooth.status.isConnected else { return }
        cubeState = .solved
        let moves = scrambleTracker.targetMoves
        cubeState = cubeState.applying(moves)
        scrambleTracker = ScrambleTracker(targetMoves: moves, startState: .solved)
        // Mark completed
        for m in moves {
            scrambleTracker.applyMove(m, currentCubeState: cubeState)
        }
        skipScrambleToInspection()
    }

    public func resetVirtualCubeSolved() {
        if bluetooth.status.isConnected {
            bluetooth.requestResetCubeSolved()
        }
        cubeState = .solved
        guideFrontYRot = 0
        guideIsScrambling = false
        generateNewScramble()
        recomputeGuidePlan()
    }

    // MARK: - Guide Mode (White-Bottom CFOP)

    /// Active y-rotation (0=Green, 1=Orange, 2=Blue, 3=Red) for the current Guide Mode step.
    public var activeGuideYRot: Int {
        if guideIsScrambling { return 0 }
        return guidePlan.currentStep?.yRotation ?? guideFrontYRot
    }

    /// Recomputes the full White-Bottom CFOP guide plan from the current live `cubeState`.
    public func recomputeGuidePlan() {
        let plan = CFOPGuideSolver.plan(forGanState: cubeState, currentYRot: guideFrontYRot)
        guidePlan = plan
        if let step = plan.currentStep {
            let viewStart = WhiteBottomMapper.ganToViewState(cubeState, yRot: step.yRotation)
            guideStepTracker = ScrambleTracker(targetMoves: step.userMoves, startState: viewStart)
        } else {
            guideStepTracker = nil
            if plan.isSolved {
                guideFrontYRot = 0
            }
        }
    }

    /// Applies a virtual move specified in the active Guide Mode view frame.
    public func applyGuideUserMove(_ userMove: CubeMove) {
        let ganMove = WhiteBottomMapper.viewToGanMove(userMove, yRot: activeGuideYRot)
        applyIncomingMove(ganMove)
    }

    /// Starts a new live 20-move Scramble Guide inside Guide Mode (using White-Bottom Green-Front moves).
    public func startGuideScramble() {
        guideFrontYRot = 0
        let moves = ScrambleGenerator.generate(length: 20)
        let userStart = WhiteBottomMapper.ganToViewState(cubeState, yRot: 0)
        guideScrambleTracker = ScrambleTracker(targetMoves: moves, startState: userStart)
        guideIsScrambling = true
    }

    /// Cancels/finishes Guide Mode scrambling and immediately computes the CFOP guide for the current cube state.
    public func finishGuideScrambleToGuide() {
        guideIsScrambling = false
        recomputeGuidePlan()
    }

    /// Applies the current Guide Mode scramble instantly on a virtual cube (when physical cube is disconnected).
    public func applyGuideScrambleVirtually() {
        guard !bluetooth.status.isConnected else { return }
        let userMoves = guideScrambleTracker.targetMoves
        let ganMoves = userMoves.map { WhiteBottomMapper.viewToGanMove($0, yRot: 0) }
        cubeState = CubeState.solved.applying(ganMoves)
        guideFrontYRot = 0
        guideIsScrambling = false
        recomputeGuidePlan()
    }

    /// Scrambles the virtual cube randomly so the user can test Guide Mode without a physical cube.
    public func scrambleForGuidePractice() {
        guard !bluetooth.status.isConnected else { return }
        let scramble = ScrambleGenerator.generate(length: 18)
        cubeState = CubeState.solved.applying(scramble)
        guideFrontYRot = 0
        guideIsScrambling = false
        recomputeGuidePlan()
    }

    private func handleGuideMove(_ ganMove: CubeMove) {
        updateLiveCFOPStatus()

        // If Guide Mode is currently guiding a scramble, track scramble progress in y=0 frame!
        if guideIsScrambling {
            let userState0 = WhiteBottomMapper.ganToViewState(cubeState, yRot: 0)
            let userMove0 = WhiteBottomMapper.ganToViewMove(ganMove, yRot: 0)
            guideScrambleTracker.applyMove(userMove0, currentCubeState: userState0)
            if guideScrambleTracker.isCompleted {
                guideIsScrambling = false
                recomputeGuidePlan()
            }
            return
        }

        if cubeState.isSolved {
            guideFrontYRot = 0
            recomputeGuidePlan()
            return
        }

        guard var tracker = guideStepTracker, let currentStep = guidePlan.currentStep else {
            recomputeGuidePlan()
            return
        }

        let stepY = currentStep.yRotation
        let viewState = WhiteBottomMapper.ganToViewState(cubeState, yRot: stepY)
        let viewMove = WhiteBottomMapper.ganToViewMove(ganMove, yRot: stepY)

        tracker.applyMove(viewMove, currentCubeState: viewState)

        // Advance immediately if the guided step finished OR if the user solved the stage via an alternate route!
        let stageAdvancedExternally: Bool = {
            switch currentStep.stage {
            case .cross:
                return CFOPAnalyzer.isCrossSolved(in: viewState, crossFace: .d)
            case .f2l:
                let nowSolved = CFOPAnalyzer.solvedF2LPairsCount(in: viewState, crossFace: .d)
                return nowSolved > guidePlan.f2lSolvedSlots
            case .oll:
                return CFOPAnalyzer.isOLLSolved(in: viewState, crossFace: .d)
            case .pll:
                return viewState.isSolved
            }
        }()

        if tracker.isCompleted || stageAdvancedExternally {
            // Remember the user's new holding orientation so subsequent steps don't unnecessarily rotate back!
            guideFrontYRot = stepY
            recomputeGuidePlan()
        } else if tracker.divergenceStack.count >= 4 {
            recomputeGuidePlan()
        } else {
            guideStepTracker = tracker
        }
    }

    public func calibrateGyro() {
        gyroCalibrationTrigger = UUID()
    }

    private func handleTimerMove(_ move: CubeMove) {
        switch timerPhase {
        case .scrambling:
            scrambleTracker.applyMove(move, currentCubeState: cubeState)
            if scrambleTracker.isCompleted {
                timerPhase = .inspection
                inspectionStartTime = Date()
                inspectionElapsedSec = 0
                solveInitialState = cubeState
            }
            updateLiveCFOPStatus()

        case .inspection:
            // First move starts the solve automatically!
            let now = Date()
            solveStartTime = now
            // solveInitialState was state BEFORE this first move
            var beforeFirst = cubeState
            beforeFirst.apply(move.inverse)
            solveInitialState = beforeFirst

            liveMoves = [TimestampedMove(move: move, timestampMs: 0)]
            elapsedMs = 0
            timerPhase = .solving
            updateLiveCFOPStatus()
            checkIfSolved()

        case .solving:
            let relMs: Int64
            if let start = solveStartTime {
                relMs = max(0, Int64(Date().timeIntervalSince(start) * 1000.0))
            } else {
                relMs = 0
            }
            elapsedMs = relMs
            liveMoves.append(TimestampedMove(move: move, timestampMs: relMs))
            updateLiveCFOPStatus()
            checkIfSolved()

        case .finished:
            // Turning cube after finish simply updates 3D view; user can click Next Scramble or press Space
            updateLiveCFOPStatus()
        }
    }

    private func updateLiveCFOPStatus() {
        let info = CFOPAnalyzer.detectLiveStage(in: cubeState, preferredCrossFace: liveCrossFace)
        liveStage = info.stage
        liveCrossFace = info.crossFace
        liveF2LPairs = info.f2lPairs
    }

    private func checkIfSolved() {
        guard cubeState.isSolved else { return }
        let finalMs: Int64
        if let start = solveStartTime {
            finalMs = max(1, Int64(Date().timeIntervalSince(start) * 1000.0))
        } else {
            finalMs = max(1, elapsedMs)
        }
        elapsedMs = finalMs
        timerPhase = .finished

        let previousBest = SolveStatistics.bestSingle(solves: store.solves)
        let analysis = CFOPAnalyzer.analyze(
            initialState: solveInitialState,
            moves: liveMoves,
            totalDurationMs: finalMs
        )
        let record = SolveRecord(
            durationMs: finalMs,
            scramble: scrambleTracker.targetMoves,
            moves: liveMoves,
            cfop: analysis,
            deviceName: bluetooth.connectedDeviceName ?? "仮想キューブ"
        )
        store.addSolve(record)
        lastSolve = record
        isNewPB = (previousBest == nil) || (finalMs < previousBest!)
    }

    // MARK: - Algorithm Drill Flow

    public func selectAlgorithm(_ alg: CubeAlgorithm) {
        selectedAlgorithm = alg
        selectedDrillCategory = alg.category
        resetDrill()
    }

    public func resetDrill() {
        drillStartTime = nil
        drillElapsedMs = 0
        drillMistakes = 0

        if drillMode == .withSetup {
            drillSetupTracker = ScrambleTracker(targetMoves: selectedAlgorithm.setupMoves, startState: cubeState)
            drillExecTracker = ScrambleTracker(targetMoves: selectedAlgorithm.moves, startState: selectedAlgorithm.caseState)
            drillPhase = .setup
        } else {
            drillSetupTracker = nil
            drillExecTracker = ScrambleTracker(targetMoves: selectedAlgorithm.moves, startState: cubeState)
            drillPhase = .ready
        }
    }

    public func pickRandomAlgorithmInCategory() {
        let list = AlgorithmLibrary.algorithms(for: selectedDrillCategory)
        guard !list.isEmpty else { return }
        if list.count == 1 {
            selectAlgorithm(list[0])
            return
        }
        let others = list.filter { $0.id != selectedAlgorithm.id }
        selectAlgorithm(others.randomElement() ?? list[0])
    }

    private func handleDrillMove(_ move: CubeMove) {
        switch drillPhase {
        case .setup:
            drillSetupTracker?.applyMove(move, currentCubeState: cubeState)
            if drillSetupTracker?.isCompleted == true {
                drillPhase = .ready
                drillExecTracker = ScrambleTracker(targetMoves: selectedAlgorithm.moves, startState: cubeState)
            }

        case .ready:
            // First move starts execution timing
            drillStartTime = Date()
            drillElapsedMs = 0
            drillMistakes = 0
            drillPhase = .executing
            let hadMistakeBefore = drillExecTracker.hasMistake
            drillExecTracker.applyMove(move, currentCubeState: drillMode == .withSetup ? cubeState : nil)
            if !hadMistakeBefore && drillExecTracker.hasMistake {
                drillMistakes += 1
            }
            checkDrillCompletion()

        case .executing:
            let hadMistakeBefore = drillExecTracker.hasMistake
            drillExecTracker.applyMove(move, currentCubeState: drillMode == .withSetup ? cubeState : nil)
            if !hadMistakeBefore && drillExecTracker.hasMistake {
                drillMistakes += 1
            }
            checkDrillCompletion()

        case .completed:
            // Allow immediate next rep in direct mode without clicking anything!
            if drillMode == .direct {
                if drillAutoRandom {
                    pickRandomAlgorithmInCategory()
                } else {
                    resetDrill()
                }
                handleDrillMove(move)
            }
        }
    }

    private func checkDrillCompletion() {
        let solvedInSetupMode = (drillMode == .withSetup && cubeState.isSolved)
        guard drillExecTracker.isCompleted || solvedInSetupMode else { return }

        let finalMs: Int64
        if let start = drillStartTime {
            finalMs = max(1, Int64(Date().timeIntervalSince(start) * 1000.0))
        } else {
            finalMs = max(1, drillElapsedMs)
        }
        drillElapsedMs = finalMs
        drillPhase = .completed

        let attempt = DrillAttempt(
            algorithmId: selectedAlgorithm.id,
            durationMs: finalMs,
            moveCount: selectedAlgorithm.moves.count,
            mistakes: drillMistakes
        )
        store.addDrillAttempt(attempt)
        drillLastAttempt = attempt
    }
}
