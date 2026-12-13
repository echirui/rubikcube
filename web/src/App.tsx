import { lazy, Suspense, useCallback, useEffect, useRef, useState } from 'react';
import {
  Bluetooth,
  Box,
  ChartLine,
  GraduationCap,
  Grid3x3,
  Timer,
} from 'lucide-react';
import { ganBluetooth, type BluetoothSnapshot, type CubeMoveAnimation, type GanEvent } from './bluetooth/ganWebBluetooth';
import { MacAddressDialog } from './components/SharedWidgets';
import {
  advanceTracker,
  analyzeCfop,
  apply_moves,
  checkWhiteBottomProgress,
  createTracker,
  detectLiveCfop,
  ensureCubeWasm,
  generate_scramble,
  is_solved,
  isTrackerCompleted,
  listAlgorithms,
  map_gan_move_to_view,
  map_gan_state_to_view,
  map_view_move_to_gan,
  planCfopGuide,
  solved_facelets,
  type AlgorithmInfo,
  type CfopGuidePlan,
  type LiveCfopStatus,
  type ScrambleTrackerState,
  type TimestampedMove,
} from './wasm/cubeEngine';
import {
  bestSingle,
  loadDrills,
  loadSolves,
  saveDrills,
  saveSolves,
  type DrillAttempt,
  type SolveRecord,
} from './store/storage';
import { TimerView, type TimerPhase } from './views/TimerView';
import type { DrillMode, DrillPhase } from './views/DrillView';

const GuideView = lazy(() => import('./views/GuideView').then((m) => ({ default: m.GuideView })));
const DrillView = lazy(() => import('./views/DrillView').then((m) => ({ default: m.DrillView })));
const StatsView = lazy(() => import('./views/StatsView').then((m) => ({ default: m.StatsView })));
const DeviceView = lazy(() => import('./views/DeviceView').then((m) => ({ default: m.DeviceView })));

type TabId = 'timer' | 'guide' | 'drills' | 'stats' | 'device';

export default function App() {
  const [wasmReady, setWasmReady] = useState(false);
  const [wasmError, setWasmError] = useState<string | null>(null);

  useEffect(() => {
    ensureCubeWasm()
      .then(() => setWasmReady(true))
      .catch((e) => setWasmError(String(e)));
  }, []);

  if (wasmError) {
    return (
      <div style={{ padding: 32 }}>
        <h2>Rust WASM の読み込みに失敗しました</h2>
        <pre className="mono">{wasmError}</pre>
      </div>
    );
  }

  if (!wasmReady) {
    return (
      <div style={{ display: 'grid', placeItems: 'center', minBlockSize: '100dvh' }}>
        <div className="muted mono">Loading Rust WebAssembly Cube Engine...</div>
      </div>
    );
  }

  return <StudioShell />;
}

function StudioShell() {
  const [tab, setTab] = useState<TabId>('timer');
  const [bt, setBt] = useState<BluetoothSnapshot>(() => ganBluetooth.getSnapshot());

  // Persistence
  const [solves, setSolves] = useState<SolveRecord[]>(() => loadSolves());
  const [drillAttempts, setDrillAttempts] = useState<DrillAttempt[]>(() => loadDrills());
  const [algorithms] = useState<AlgorithmInfo[]>(() => listAlgorithms());

  // Live Cube State
  const [facelets, setFacelets] = useState<string>(() => solved_facelets());
  const [lastAnimatedMove, setLastAnimatedMove] = useState<CubeMoveAnimation | null>(null);
  const animCounterRef = useRef(0);
  const lastMoveTimeRef = useRef(0);
  const hasInitialFaceletSyncRef = useRef(false);
  const forceFaceletSyncRef = useRef(false);
  const [gyroEnabled, setGyroEnabled] = useState(true);
  const [calibrationTrigger, setCalibrationTrigger] = useState(0);

  // Timer State
  const [timerPhase, setTimerPhase] = useState<TimerPhase>('scrambling');
  const [timerTracker, setTimerTracker] = useState<ScrambleTrackerState>(() =>
    createTracker(generate_scramble(20), solved_facelets()),
  );
  const [elapsedMs, setElapsedMs] = useState(0);
  const [solveStartPerfMs, setSolveStartPerfMs] = useState<number | null>(null);
  const [inspectionStartPerfMs, setInspectionStartPerfMs] = useState<number | null>(null);
  const [liveMoves, setLiveMoves] = useState<TimestampedMove[]>([]);
  const [liveCfop, setLiveCfop] = useState<LiveCfopStatus>({ stage: 'Cross', crossFace: 'U', f2lPairs: 0 });
  const [lastSolve, setLastSolve] = useState<SolveRecord | null>(() => loadSolves()[0] ?? null);
  const [isNewPb, setIsNewPb] = useState(false);

  const solveStartRef = useRef<number | null>(null);
  const solveInitialFaceletsRef = useRef<string>(solved_facelets());

  // Guide Mode State
  const [guideFrontYRot, setGuideFrontYRot] = useState(0);
  const [guidePlan, setGuidePlan] = useState<CfopGuidePlan>(() => planCfopGuide(solved_facelets(), 0));
  const [guideStepTracker, setGuideStepTracker] = useState<ScrambleTrackerState | null>(null);
  const [guideIsScrambling, setGuideIsScrambling] = useState(false);
  const [guideScrambleTracker, setGuideScrambleTracker] = useState<ScrambleTrackerState>(() =>
    createTracker(generate_scramble(20), solved_facelets()),
  );

  // Drill State
  const [drillCategory, setDrillCategory] = useState<'PLL' | 'OLL' | 'F2L'>('PLL');
  const [selectedAlg, setSelectedAlg] = useState<AlgorithmInfo>(() => algorithms[0]);
  const [drillMode, setDrillMode] = useState<DrillMode>('direct');
  const [drillPhase, setDrillPhase] = useState<DrillPhase>('ready');
  const [drillSetupTracker, setDrillSetupTracker] = useState<ScrambleTrackerState | null>(null);
  const [drillExecTracker, setDrillExecTracker] = useState<ScrambleTrackerState>(() =>
    createTracker(algorithms[0].moves, solved_facelets()),
  );
  const [drillElapsedMs, setDrillElapsedMs] = useState(0);
  const [drillStartPerfMs, setDrillStartPerfMs] = useState<number | null>(null);
  const [drillMistakes, setDrillMistakes] = useState(0);
  const [drillAutoRandom, setDrillAutoRandom] = useState(false);
  const drillStartRef = useRef<number | null>(null);

  // Manual MAC Dialog State
  const [macDialog, setMacDialog] = useState<{
    open: boolean;
    deviceName: string;
    initialMac: string;
    resolve: ((val: string | null) => void) | null;
  }>({ open: false, deviceName: '', initialMac: '', resolve: null });

  // Latest state refs so BLE callback never reads stale closures
  const latestRef = useRef({
    tab,
    facelets,
    timerPhase,
    timerTracker,
    liveMoves,
    liveCfop,
    solves,
    bt,
    guideFrontYRot,
    guidePlan,
    guideStepTracker,
    guideIsScrambling,
    guideScrambleTracker,
    drillCategory,
    selectedAlg,
    drillMode,
    drillPhase,
    drillSetupTracker,
    drillExecTracker,
    drillMistakes,
    drillAutoRandom,
  });
  latestRef.current = {
    tab,
    facelets,
    timerPhase,
    timerTracker,
    liveMoves,
    liveCfop,
    solves,
    bt,
    guideFrontYRot,
    guidePlan,
    guideStepTracker,
    guideIsScrambling,
    guideScrambleTracker,
    drillCategory,
    selectedAlg,
    drillMode,
    drillPhase,
    drillSetupTracker,
    drillExecTracker,
    drillMistakes,
    drillAutoRandom,
  };

  // Subscribe to Bluetooth snapshot (60fps stopwatch is now isolated in <LiveStopwatch />!)
  useEffect(() => ganBluetooth.subscribeSnapshot(setBt), []);

  const recomputeGuide = useCallback((ganFacelets: string, yRot: number) => {
    const plan = planCfopGuide(ganFacelets, yRot);
    latestRef.current.guidePlan = plan;
    setGuidePlan(plan);
    if (plan.currentStep) {
      const viewStart = map_gan_state_to_view(ganFacelets, plan.currentStep.yRotation);
      const nextTracker = createTracker(plan.currentStep.userMoves, viewStart);
      latestRef.current.guideStepTracker = nextTracker;
      setGuideStepTracker(nextTracker);
    } else {
      latestRef.current.guideStepTracker = null;
      setGuideStepTracker(null);
      if (plan.isSolved) {
        latestRef.current.guideFrontYRot = 0;
        setGuideFrontYRot(0);
      }
    }
  }, []);

  const resetDrillFor = useCallback((alg: AlgorithmInfo, mode: DrillMode, curFacelets: string) => {
    drillStartRef.current = null;
    setDrillStartPerfMs(null);
    setDrillElapsedMs(0);
    latestRef.current.drillMistakes = 0;
    setDrillMistakes(0);
    if (mode === 'withSetup') {
      const setupT = createTracker(alg.setupMoves, curFacelets);
      const execT = createTracker(alg.moves, alg.caseFacelets);
      latestRef.current.drillSetupTracker = setupT;
      latestRef.current.drillExecTracker = execT;
      latestRef.current.drillPhase = 'setup';
      setDrillSetupTracker(setupT);
      setDrillExecTracker(execT);
      setDrillPhase('setup');
    } else {
      const execT = createTracker(alg.moves, curFacelets);
      latestRef.current.drillSetupTracker = null;
      latestRef.current.drillExecTracker = execT;
      latestRef.current.drillPhase = 'ready';
      setDrillSetupTracker(null);
      setDrillExecTracker(execT);
      setDrillPhase('ready');
    }
  }, []);

  const handleIncomingMove = useCallback(
    (ganMove: string) => {
      // IMPORTANT: Synchronously mutate `latestRef.current` as we advance state so that
      // rapid turns or multi-move history bursts in the same React batch NEVER read stale state!
      const cur = latestRef.current;
      const beforeFacelets = cur.facelets;
      const nextFacelets = apply_moves(beforeFacelets, ganMove);
      cur.facelets = nextFacelets;
      lastMoveTimeRef.current = performance.now();
      setFacelets(nextFacelets);

      animCounterRef.current += 1;
      const moveAnim: CubeMoveAnimation = {
        move: ganMove,
        beforeFacelets,
        afterFacelets: nextFacelets,
        id: animCounterRef.current,
      };
      // Direct BLE -> Three.js animation dispatch (bypasses React reconciler latency!)
      ganBluetooth.emitMoveAnimation(moveAnim);
      setLastAnimatedMove(moveAnim);

      const nextLiveCfop = detectLiveCfop(nextFacelets, cur.liveCfop.crossFace);
      cur.liveCfop = nextLiveCfop;
      setLiveCfop(nextLiveCfop);

      if (cur.tab === 'timer') {
        if (cur.timerPhase === 'scrambling') {
          const nextTracker = advanceTracker(cur.timerTracker, ganMove, nextFacelets);
          cur.timerTracker = nextTracker;
          setTimerTracker(nextTracker);
          if (isTrackerCompleted(nextTracker)) {
            cur.timerPhase = 'inspection';
            setTimerPhase('inspection');
            setInspectionStartPerfMs(performance.now());
            setSolveStartPerfMs(null);
            solveInitialFaceletsRef.current = nextFacelets;
          }
        } else if (cur.timerPhase === 'inspection') {
          const now = performance.now();
          solveStartRef.current = now;
          setSolveStartPerfMs(now);
          setInspectionStartPerfMs(null);
          solveInitialFaceletsRef.current = beforeFacelets;
          const initialMoves: TimestampedMove[] = [{ moveStr: ganMove, timestampMs: 0 }];
          cur.liveMoves = initialMoves;
          setLiveMoves(initialMoves);
          setElapsedMs(0);
          cur.timerPhase = 'solving';
          setTimerPhase('solving');
          if (is_solved(nextFacelets)) {
            finishSolve(1, initialMoves, cur.timerTracker.targetMoves);
          }
        } else if (cur.timerPhase === 'solving') {
          const relMs = solveStartRef.current !== null ? Math.max(0, Math.round(performance.now() - solveStartRef.current)) : 0;
          setElapsedMs(relMs);
          const nextMoves = [...cur.liveMoves, { moveStr: ganMove, timestampMs: relMs }];
          cur.liveMoves = nextMoves;
          setLiveMoves(nextMoves);
          if (is_solved(nextFacelets)) {
            finishSolve(Math.max(1, relMs), nextMoves, cur.timerTracker.targetMoves);
          }
        }
      } else if (cur.tab === 'guide') {
        if (cur.guideIsScrambling) {
          const view0 = map_gan_state_to_view(nextFacelets, 0);
          const mv0 = map_gan_move_to_view(ganMove, 0);
          const nextT = advanceTracker(cur.guideScrambleTracker, mv0, view0);
          cur.guideScrambleTracker = nextT;
          setGuideScrambleTracker(nextT);
          if (isTrackerCompleted(nextT)) {
            cur.guideIsScrambling = false;
            setGuideIsScrambling(false);
            recomputeGuide(nextFacelets, 0);
          }
          return;
        }
        if (is_solved(nextFacelets)) {
          cur.guideFrontYRot = 0;
          setGuideFrontYRot(0);
          recomputeGuide(nextFacelets, 0);
          return;
        }
        const step = cur.guidePlan.currentStep;
        if (!step || !cur.guideStepTracker) {
          recomputeGuide(nextFacelets, cur.guideFrontYRot);
          return;
        }
        const stepY = step.yRotation;
        const viewState = map_gan_state_to_view(nextFacelets, stepY);
        const viewMove = map_gan_move_to_view(ganMove, stepY);
        const nextT = advanceTracker(cur.guideStepTracker, viewMove, viewState);

        // Ultra-fast O(1) stage check (avoids running full 4-slot F2L BFS on every single turn!)
        const prog = checkWhiteBottomProgress(nextFacelets);
        const stageOrder = ['Cross', 'F2L', 'OLL', 'PLL'];
        const advancedExternally =
          prog.isSolved ||
          stageOrder.indexOf(prog.activeStage) > stageOrder.indexOf(step.stage) ||
          (step.stage === 'F2L' && prog.f2lSolvedSlots > cur.guidePlan.f2lSolvedSlots);

        if (isTrackerCompleted(nextT) || advancedExternally) {
          cur.guideFrontYRot = stepY;
          setGuideFrontYRot(stepY);
          recomputeGuide(nextFacelets, stepY);
        } else if (nextT.divergenceStack.length >= 4) {
          recomputeGuide(nextFacelets, cur.guideFrontYRot);
        } else {
          cur.guideStepTracker = nextT;
          setGuideStepTracker(nextT);
        }
      } else if (cur.tab === 'drills') {
        handleDrillMove(ganMove, beforeFacelets, nextFacelets);
      }

      function finishSolve(finalMs: number, moves: TimestampedMove[], scramble: string[]) {
        solveStartRef.current = null;
        setSolveStartPerfMs(null);
        setElapsedMs(finalMs);
        cur.timerPhase = 'finished';
        setTimerPhase('finished');
        const prevBest = bestSingle(cur.solves);
        const analysis = analyzeCfop(solveInitialFaceletsRef.current, moves, finalMs);
        const record: SolveRecord = {
          id: crypto.randomUUID(),
          dateIso: new Date().toISOString(),
          durationMs: finalMs,
          scramble,
          moves,
          cfop: analysis,
          deviceName: cur.bt.deviceName || '仮想キューブ',
        };
        const nextList = [record, ...cur.solves];
        cur.solves = nextList;
        setSolves(nextList);
        saveSolves(nextList);
        setLastSolve(record);
        setIsNewPb(prevBest === null || finalMs < prevBest);
      }

      function handleDrillMove(mv: string, prevFacelets: string, newFacelets: string) {
        if (cur.drillPhase === 'setup' && cur.drillSetupTracker) {
          const nextSetup = advanceTracker(cur.drillSetupTracker, mv, newFacelets);
          cur.drillSetupTracker = nextSetup;
          setDrillSetupTracker(nextSetup);
          if (isTrackerCompleted(nextSetup)) {
            const nextExec = createTracker(cur.selectedAlg.moves, newFacelets);
            cur.drillPhase = 'ready';
            cur.drillExecTracker = nextExec;
            setDrillPhase('ready');
            setDrillExecTracker(nextExec);
          }
          return;
        }
        if (cur.drillPhase === 'completed') {
          if (cur.drillMode === 'direct') {
            let nextAlg = cur.selectedAlg;
            if (cur.drillAutoRandom) {
              const pool = algorithms.filter((a) => a.category === cur.drillCategory && a.id !== cur.selectedAlg.id);
              if (pool.length > 0) nextAlg = pool[Math.floor(Math.random() * pool.length)];
              cur.selectedAlg = nextAlg;
              setSelectedAlg(nextAlg);
            }
            const freshTracker = createTracker(nextAlg.moves, prevFacelets);
            const startNow = performance.now();
            drillStartRef.current = startNow;
            setDrillStartPerfMs(startNow);
            setDrillElapsedMs(0);
            const tAfter = advanceTracker(freshTracker, mv);
            const mistake = tAfter.divergenceStack.length > 0 ? 1 : 0;
            cur.drillMistakes = mistake;
            cur.drillExecTracker = tAfter;
            cur.drillPhase = 'executing';
            setDrillMistakes(mistake);
            setDrillExecTracker(tAfter);
            setDrillPhase('executing');
            if (isTrackerCompleted(tAfter)) completeDrill(nextAlg, 1, mistake);
          }
          return;
        }

        let startTs = drillStartRef.current;
        let mistakes = cur.drillMistakes;
        if (cur.drillPhase === 'ready') {
          startTs = performance.now();
          drillStartRef.current = startTs;
          setDrillStartPerfMs(startTs);
          setDrillElapsedMs(0);
          mistakes = 0;
          cur.drillMistakes = 0;
          cur.drillPhase = 'executing';
          setDrillMistakes(0);
          setDrillPhase('executing');
        }
        const hadMistake = cur.drillExecTracker.divergenceStack.length > 0;
        const nextExec = advanceTracker(
          cur.drillExecTracker,
          mv,
          cur.drillMode === 'withSetup' ? newFacelets : undefined,
        );
        if (!hadMistake && nextExec.divergenceStack.length > 0) {
          mistakes += 1;
          cur.drillMistakes = mistakes;
          setDrillMistakes(mistakes);
        }
        cur.drillExecTracker = nextExec;
        setDrillExecTracker(nextExec);
        const solvedSetup = cur.drillMode === 'withSetup' && is_solved(newFacelets);
        if (isTrackerCompleted(nextExec) || solvedSetup) {
          const dur = startTs !== null ? Math.max(1, Math.round(performance.now() - startTs)) : 1;
          completeDrill(cur.selectedAlg, dur, mistakes);
        }
      }

      function completeDrill(alg: AlgorithmInfo, durMs: number, mistakes: number) {
        drillStartRef.current = null;
        setDrillStartPerfMs(null);
        setDrillElapsedMs(durMs);
        cur.drillPhase = 'completed';
        setDrillPhase('completed');
        const att: DrillAttempt = {
          id: crypto.randomUUID(),
          algorithmId: alg.id,
          dateIso: new Date().toISOString(),
          durationMs: durMs,
          moveCount: alg.moves.length,
          mistakes,
        };
        setDrillAttempts((prev) => {
          const next = [att, ...prev];
          saveDrills(next);
          return next;
        });
      }
    },
    [algorithms, recomputeGuide],
  );

  // Subscribe to Bluetooth MOVE, FACELETS & DISCONNECT events
  useEffect(() => {
    return ganBluetooth.subscribeEvents((ev: GanEvent) => {
      if (ev.type === 'MOVE') {
        handleIncomingMove(ev.move);
      } else if (ev.type === 'FACELETS') {
        const cur = latestRef.current;
        const isFirstOrManual = !hasInitialFaceletSyncRef.current || forceFaceletSyncRef.current;
        hasInitialFaceletSyncRef.current = true;
        forceFaceletSyncRef.current = false;

        // Ignore periodic keep-alive FACELETS if state already matches or user just turned < 450ms ago
        if (!isFirstOrManual) {
          if (ev.facelets === cur.facelets) return;
          if (performance.now() - lastMoveTimeRef.current < 450) return;
        }
        if (cur.timerPhase !== 'solving') {
          cur.facelets = ev.facelets;
          setFacelets(ev.facelets);
          const nextCfop = detectLiveCfop(ev.facelets, cur.liveCfop.crossFace);
          cur.liveCfop = nextCfop;
          setLiveCfop(nextCfop);
          if (cur.tab === 'guide' && !cur.guideIsScrambling) {
            recomputeGuide(ev.facelets, cur.guideFrontYRot);
          }
        }
      } else if (ev.type === 'DISCONNECT') {
        hasInitialFaceletSyncRef.current = false;
      }
    });
  }, [handleIncomingMove, recomputeGuide]);

  const promptForMac = useCallback((deviceName: string, initialMac: string) => {
    return new Promise<string | null>((resolve) => {
      setMacDialog({ open: true, deviceName, initialMac, resolve });
    });
  }, []);

  const handleSyncFacelets = useCallback(() => {
    forceFaceletSyncRef.current = true;
    ganBluetooth.sendCommand('REQUEST_FACELETS');
  }, []);

  const handleConnect = useCallback(() => {
    hasInitialFaceletSyncRef.current = false;
    void ganBluetooth.connect(promptForMac);
  }, [promptForMac]);

  const handleConnectAllDevices = useCallback(() => {
    hasInitialFaceletSyncRef.current = false;
    void ganBluetooth.connect(promptForMac, { acceptAllDevices: true });
  }, [promptForMac]);

  const handleEditMac = useCallback(async () => {
    const mac = await promptForMac(bt.deviceName || 'GAN Cube', bt.macAddress || '');
    if (mac) {
      await ganBluetooth.editSavedMac(mac);
    }
  }, [bt.deviceName, bt.macAddress, promptForMac]);

  const handleNewScramble = useCallback(() => {
    const moves = generate_scramble(20);
    setTimerTracker(createTracker(moves, latestRef.current.facelets));
    setTimerPhase('scrambling');
    setElapsedMs(0);
    setSolveStartPerfMs(null);
    setInspectionStartPerfMs(null);
    setLiveMoves([]);
    solveStartRef.current = null;
    setIsNewPb(false);
  }, []);

  const handleSkipScramble = useCallback(() => {
    setTimerPhase('inspection');
    setInspectionStartPerfMs(performance.now());
    setSolveStartPerfMs(null);
    setElapsedMs(0);
    setLiveMoves([]);
    solveInitialFaceletsRef.current = latestRef.current.facelets;
  }, []);

  const handleApplyVirtualScramble = useCallback(() => {
    if (bt.connected) return;
    const moves = latestRef.current.timerTracker.targetMoves;
    const scrambled = apply_moves(solved_facelets(), moves.join(' '));
    latestRef.current.facelets = scrambled;
    setFacelets(scrambled);
    setTimerTracker({
      ...latestRef.current.timerTracker,
      currentIndex: moves.length,
      halfTurnCompleted: null,
      divergenceStack: [],
      targetFacelets: scrambled,
    });
    setTimerPhase('inspection');
    setInspectionStartPerfMs(performance.now());
    setSolveStartPerfMs(null);
    solveInitialFaceletsRef.current = scrambled;
    setLiveCfop(detectLiveCfop(scrambled));
  }, [bt.connected]);

  const handleResetSolved = useCallback(() => {
    if (bt.connected) {
      ganBluetooth.sendCommand('REQUEST_RESET');
      setTimeout(() => ganBluetooth.sendCommand('REQUEST_FACELETS'), 250);
    }
    const s = solved_facelets();
    setFacelets(s);
    setGuideFrontYRot(0);
    setGuideIsScrambling(false);
    recomputeGuide(s, 0);
    const moves = generate_scramble(20);
    setTimerTracker(createTracker(moves, s));
    setTimerPhase('scrambling');
    setElapsedMs(0);
    setLiveMoves([]);
    setLiveCfop({ stage: 'Cross', crossFace: 'U', f2lPairs: 0 });
  }, [bt.connected, recomputeGuide]);

  const activeGuideYRot = guideIsScrambling ? 0 : guidePlan.currentStep?.yRotation ?? guideFrontYRot;

  const navItems: { id: TabId; label: string; icon: typeof Timer }[] = [
    { id: 'timer', label: 'タイマー & ソルブ', icon: Timer },
    { id: 'guide', label: 'ガイドモード (白下CFOP)', icon: GraduationCap },
    { id: 'drills', label: '手順ドリル (全57 OLL/21 PLL)', icon: Grid3x3 },
    { id: 'stats', label: '統計 & 履歴', icon: ChartLine },
    { id: 'device', label: 'デバイス設定', icon: Bluetooth },
  ];

  return (
    <div className="app-shell">
      <nav className="sidebar" aria-label="メインナビゲーション">
        <div className="brand">
          <div className="brand-icon">
            <Box size={20} />
          </div>
          <div>
            <p className="brand-title">GAN Cube Studio</p>
            <p className="brand-sub">Rust + WASM + Three.js</p>
          </div>
        </div>

        <div className="nav-list">
          {navItems.map((item) => {
            const Icon = item.icon;
            return (
              <button
                key={item.id}
                type="button"
                className={`nav-item ${tab === item.id ? 'active' : ''}`}
                onClick={() => {
                  setTab(item.id);
                  if (item.id === 'guide' && !guideIsScrambling) {
                    recomputeGuide(latestRef.current.facelets, latestRef.current.guideFrontYRot);
                  }
                }}
              >
                <Icon size={17} />
                <span>{item.label}</span>
              </button>
            );
          })}
        </div>

        <div className="sidebar-ble-card">
          <div className="row-between">
            <div className="row" style={{ gap: 6 }}>
              <span
                style={{
                  inlineSize: 8,
                  blockSize: 8,
                  borderRadius: '50%',
                  background: bt.connected ? '#22c55e' : '#f59e0b',
                }}
              />
              <strong style={{ fontSize: 12.5 }}>
                {bt.connected ? bt.deviceName || '接続済み' : 'キューブ未接続'}
              </strong>
            </div>
            {bt.batteryLevel !== null && (
              <span className="mono muted" style={{ fontSize: 11.5 }}>{bt.batteryLevel}%</span>
            )}
          </div>

          {bt.connected ? (
            <div className="row-between">
              <div className="row" style={{ gap: 5 }}>
                {bt.generation && (
                  <span className="pill" style={{ fontSize: 10.5, background: 'rgba(59,130,246,0.2)', color: '#60a5fa' }}>
                    {bt.generation}
                  </span>
                )}
                {bt.gyroActive && (
                  <span className="pill" style={{ fontSize: 10.5, background: 'rgba(34,197,94,0.2)', color: '#4ade80' }}>
                    Gyro
                  </span>
                )}
              </div>
              <button
                type="button"
                className="btn btn-sm btn-danger"
                onClick={() => ganBluetooth.disconnect()}
              >
                切断
              </button>
            </div>
          ) : (
            <button
              type="button"
              className="btn btn-primary btn-sm"
              style={{ inlineSize: '100%' }}
              disabled={bt.connecting}
              onClick={handleConnect}
            >
              <Bluetooth size={13} /> {bt.connecting ? '接続中...' : 'キューブに接続'}
            </button>
          )}
        </div>
      </nav>

      <main className="main-area">
        {bt.error && tab !== 'device' && (
          <div
            role="alert"
            style={{
              marginBlockEnd: 12,
              padding: '10px 14px',
              borderRadius: 10,
              background: 'rgba(239,68,68,0.16)',
              border: '1px solid rgba(239,68,68,0.35)',
              color: '#fca5a5',
              fontSize: 13,
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              gap: 12,
            }}
          >
            <span>{bt.error}</span>
            <div className="row" style={{ gap: 6, flexShrink: 0 }}>
              {bt.connected && (
                <button type="button" className="btn btn-sm btn-primary" onClick={handleEditMac}>
                  MAC変更
                </button>
              )}
              <button type="button" className="btn btn-sm" onClick={() => setTab('device')}>
                接続設定を開く
              </button>
              <button type="button" className="btn btn-sm" onClick={() => ganBluetooth.clearError()}>
                閉じる
              </button>
            </div>
          </div>
        )}
        {tab === 'timer' && (
          <TimerView
            facelets={facelets}
            lastAnimatedMove={lastAnimatedMove}
            bt={bt}
            gyroEnabled={gyroEnabled}
            onToggleGyro={setGyroEnabled}
            calibrationTrigger={calibrationTrigger}
            onCalibrateGyro={() => setCalibrationTrigger((c) => c + 1)}
            onSyncFacelets={handleSyncFacelets}
            phase={timerPhase}
            tracker={timerTracker}
            elapsedMs={elapsedMs}
            solveStartPerfMs={solveStartPerfMs}
            inspectionStartPerfMs={inspectionStartPerfMs}
            liveMoves={liveMoves}
            liveCfop={liveCfop}
            solves={solves}
            lastSolve={lastSolve}
            isNewPb={isNewPb}
            onNewScramble={handleNewScramble}
            onSkipScramble={handleSkipScramble}
            onApplyVirtualScramble={handleApplyVirtualScramble}
            onResetSolved={handleResetSolved}
            onVirtualMove={handleIncomingMove}
          />
        )}

        <Suspense fallback={<div className="card muted mono" style={{ padding: 24 }}>画面を読み込み中...</div>}>
          {tab === 'guide' && (
            <GuideView
              facelets={facelets}
              lastAnimatedMove={lastAnimatedMove}
              bt={bt}
              gyroEnabled={gyroEnabled}
              onToggleGyro={setGyroEnabled}
              calibrationTrigger={calibrationTrigger}
              onCalibrateGyro={() => setCalibrationTrigger((c) => c + 1)}
              onSyncFacelets={handleSyncFacelets}
              plan={guidePlan}
              stepTracker={guideStepTracker}
              isScrambling={guideIsScrambling}
              scrambleTracker={guideScrambleTracker}
              activeYRot={activeGuideYRot}
              onStartScramble={() => {
                setGuideFrontYRot(0);
                const moves = generate_scramble(20);
                const viewStart = map_gan_state_to_view(latestRef.current.facelets, 0);
                setGuideScrambleTracker(createTracker(moves, viewStart));
                setGuideIsScrambling(true);
              }}
              onFinishScrambleToGuide={() => {
                setGuideIsScrambling(false);
                recomputeGuide(latestRef.current.facelets, latestRef.current.guideFrontYRot);
              }}
              onApplyVirtualScramble={() => {
                if (bt.connected) return;
                const userMoves = latestRef.current.guideScrambleTracker.targetMoves;
                const ganMoves = userMoves.map((m) => map_view_move_to_gan(m, 0));
                const scrambled = apply_moves(solved_facelets(), ganMoves.join(' '));
                latestRef.current.facelets = scrambled;
                setFacelets(scrambled);
                setGuideFrontYRot(0);
                setGuideIsScrambling(false);
                recomputeGuide(scrambled, 0);
              }}
              onRecompute={() => recomputeGuide(latestRef.current.facelets, latestRef.current.guideFrontYRot)}
              onResetSolved={handleResetSolved}
              onVirtualGuideMove={(viewMv) => {
                const ganMv = map_view_move_to_gan(viewMv, activeGuideYRot);
                handleIncomingMove(ganMv);
              }}
            />
          )}

          {tab === 'drills' && (
            <DrillView
              algorithms={algorithms}
              selectedCategory={drillCategory}
              onSelectCategory={(cat) => {
                setDrillCategory(cat);
                const first = algorithms.find((a) => a.category === cat);
                if (first) {
                  setSelectedAlg(first);
                  resetDrillFor(first, drillMode, latestRef.current.facelets);
                }
              }}
              selectedAlg={selectedAlg}
              onSelectAlg={(alg) => {
                setSelectedAlg(alg);
                setDrillCategory(alg.category);
                resetDrillFor(alg, drillMode, latestRef.current.facelets);
              }}
              mode={drillMode}
              onModeChange={(m) => {
                setDrillMode(m);
                resetDrillFor(selectedAlg, m, latestRef.current.facelets);
              }}
              phase={drillPhase}
              setupTracker={drillSetupTracker}
              execTracker={drillExecTracker}
              elapsedMs={drillElapsedMs}
              drillStartPerfMs={drillStartPerfMs}
              mistakes={drillMistakes}
              autoRandom={drillAutoRandom}
              onAutoRandomChange={setDrillAutoRandom}
              onPickRandom={() => {
                const pool = algorithms.filter((a) => a.category === drillCategory && a.id !== selectedAlg.id);
                const chosen = pool[Math.floor(Math.random() * pool.length)] || selectedAlg;
                setSelectedAlg(chosen);
                resetDrillFor(chosen, drillMode, latestRef.current.facelets);
              }}
              onResetDrill={() => resetDrillFor(selectedAlg, drillMode, latestRef.current.facelets)}
              attempts={drillAttempts}
              facelets={facelets}
              lastAnimatedMove={lastAnimatedMove}
              bt={bt}
              gyroEnabled={gyroEnabled}
              calibrationTrigger={calibrationTrigger}
              onVirtualMove={handleIncomingMove}
            />
          )}

          {tab === 'stats' && (
            <StatsView
              solves={solves}
              onDeleteSolve={(id) => {
                setSolves((prev) => {
                  const next = prev.filter((s) => s.id !== id);
                  saveSolves(next);
                  return next;
                });
              }}
              onClearAll={() => {
                setSolves([]);
                saveSolves([]);
                setLastSolve(null);
              }}
            />
          )}

          {tab === 'device' && (
            <DeviceView
              bt={bt}
              onConnect={handleConnect}
              onConnectAllDevices={handleConnectAllDevices}
              onDisconnect={() => ganBluetooth.disconnect()}
              onEditMac={handleEditMac}
              onSyncFacelets={handleSyncFacelets}
              onResetSolved={handleResetSolved}
              onCalibrateGyro={() => setCalibrationTrigger((c) => c + 1)}
              onVirtualMove={handleIncomingMove}
            />
          )}
        </Suspense>
      </main>

      <MacAddressDialog
        open={macDialog.open}
        deviceName={macDialog.deviceName}
        initialMac={macDialog.initialMac}
        onConfirm={(mac) => {
          const res = macDialog.resolve;
          setMacDialog({ open: false, deviceName: '', initialMac: '', resolve: null });
          res?.(mac);
        }}
        onCancel={() => {
          const res = macDialog.resolve;
          setMacDialog({ open: false, deviceName: '', initialMac: '', resolve: null });
          res?.(null);
        }}
      />
    </div>
  );
}
