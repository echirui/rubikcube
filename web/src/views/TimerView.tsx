import { Crosshair, Play, RotateCcw, RefreshCw, Shuffle, Sparkles, Crown } from 'lucide-react';
import { Cube3D, type CubeMoveAnimation } from '../components/Cube3D';
import { CfopBreakdownCard, LiveStopwatch, MoveTrackerBar, VirtualMovePad } from '../components/SharedWidgets';
import type { BluetoothSnapshot } from '../bluetooth/ganWebBluetooth';
import {
  GAN_FACE_JP_COLOR,
  STAGE_COLORS,
  getNextExpectedMove,
  getRecoveryMoves,
  simplify_moves,
  type CfopStage,
  type LiveCfopStatus,
  type ScrambleTrackerState,
  type TimestampedMove,
} from '../wasm/cubeEngine';
import {
  averageOf,
  bestSingle,
  formatTime,
  formatTimePrecise,
  meanTps,
  type SolveRecord,
} from '../store/storage';

export type TimerPhase = 'scrambling' | 'inspection' | 'solving' | 'finished';

interface TimerViewProps {
  facelets: string;
  lastAnimatedMove: CubeMoveAnimation | null;
  bt: BluetoothSnapshot;
  gyroEnabled: boolean;
  onToggleGyro: (v: boolean) => void;
  calibrationTrigger: number;
  onCalibrateGyro: () => void;
  onSyncFacelets: () => void;
  phase: TimerPhase;
  tracker: ScrambleTrackerState;
  elapsedMs: number;
  solveStartPerfMs: number | null;
  inspectionStartPerfMs: number | null;
  liveMoves: TimestampedMove[];
  liveCfop: LiveCfopStatus;
  solves: SolveRecord[];
  lastSolve: SolveRecord | null;
  isNewPb: boolean;
  onNewScramble: () => void;
  onSkipScramble: () => void;
  onApplyVirtualScramble: () => void;
  onResetSolved: () => void;
  onVirtualMove: (mv: string) => void;
}

const STAGES: CfopStage[] = ['Cross', 'F2L', 'OLL', 'PLL'];

export function TimerView(props: TimerViewProps) {
  const {
    facelets,
    lastAnimatedMove,
    bt,
    gyroEnabled,
    onToggleGyro,
    calibrationTrigger,
    onCalibrateGyro,
    onSyncFacelets,
    phase,
    tracker,
    elapsedMs,
    solveStartPerfMs,
    inspectionStartPerfMs,
    liveMoves,
    liveCfop,
    solves,
    lastSolve,
    isNewPb,
    onNewScramble,
    onSkipScramble,
    onApplyVirtualScramble,
    onResetSolved,
    onVirtualMove,
  } = props;

  const scrambleTitle =
    phase === 'scrambling'
      ? 'スクランブルガイド（指示通りに回してください）'
      : phase === 'inspection'
        ? 'スクランブル完了 — キューブを回すと自動スタート'
        : phase === 'solving'
          ? 'ソルブ中'
          : '今回のスクランブル';

  const phaseLabel =
    phase === 'scrambling'
      ? 'スクランブル中'
      : phase === 'inspection'
        ? 'インスペクション（1手目で自動スタート）'
        : phase === 'solving'
          ? '計測中'
          : '完成！';

  const timerColor =
    phase === 'scrambling'
      ? 'var(--text-muted)'
      : phase === 'inspection'
        ? '#f59e0b'
        : phase === 'finished'
          ? '#22c55e'
          : 'var(--text-primary)';

  const stopwatchMode =
    phase === 'scrambling'
      ? 'idle'
      : phase === 'inspection'
        ? 'inspection'
        : phase === 'solving'
          ? 'solving'
          : 'finished';
  const stopwatchStart = phase === 'inspection' ? inspectionStartPerfMs : solveStartPerfMs;

  const moveCount = liveMoves.length > 0 ? simplify_moves(liveMoves.map((m) => m.moveStr).join(' ')).length : 0;
  const liveTps = elapsedMs > 50 ? moveCount / (elapsedMs / 1000) : 0;
  const nextMove = getNextExpectedMove(tracker);
  const hasMistake = getRecoveryMoves(tracker).length > 0;

  const stageState = (st: CfopStage): 'pending' | 'active' | 'done' => {
    if (phase === 'finished') return 'done';
    if (phase === 'scrambling') return 'pending';
    const ci = STAGES.indexOf(liveCfop.stage);
    const i = STAGES.indexOf(st);
    if (i < ci) return 'done';
    if (i === ci) return 'active';
    return 'pending';
  };

  const best = bestSingle(solves);
  const ao5 = averageOf(5, solves);
  const ao12 = averageOf(12, solves);

  return (
    <div className="page-stack">
      <MoveTrackerBar tracker={tracker} title={scrambleTitle} accentColor="#3b82f6" />

      <div className="split-2">
        <div style={{ display: 'flex', flexDirection: 'column', gap: 14, minInlineSize: 0 }}>
          <section className="card" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <div className="row-between">
              <span
                className="pill"
                style={{
                  background: `color-mix(in srgb, ${timerColor} 18%, transparent)`,
                  color: timerColor,
                }}
              >
                {phaseLabel}
              </span>
              {phase === 'finished' && isNewPb && (
                <span className="pill" style={{ background: 'rgba(245,158,11,0.2)', color: '#f59e0b' }}>
                  <Crown size={14} /> 自己ベスト更新！
                </span>
              )}
            </div>

            <LiveStopwatch
              mode={stopwatchMode}
              startPerfMs={stopwatchStart}
              staticMs={elapsedMs}
              style={{ color: timerColor }}
            />

            <div className="row" style={{ justifyContent: 'center', gap: 28 }}>
              <div style={{ textAlign: 'center' }}>
                <div className="muted" style={{ fontSize: 11.5 }}>手数</div>
                <div className="mono" style={{ fontSize: 17, fontWeight: 700 }}>{moveCount}</div>
              </div>
              <div style={{ textAlign: 'center' }}>
                <div className="muted" style={{ fontSize: 11.5 }}>TPS</div>
                <div className="mono" style={{ fontSize: 17, fontWeight: 700 }}>{liveTps.toFixed(2)}</div>
              </div>
              <div style={{ textAlign: 'center' }}>
                <div className="muted" style={{ fontSize: 11.5 }}>Cross面</div>
                <div className="mono" style={{ fontSize: 17, fontWeight: 700 }}>
                  {GAN_FACE_JP_COLOR[liveCfop.crossFace]} ({liveCfop.crossFace})
                </div>
              </div>
            </div>

            <div className="stage-strip">
              {STAGES.map((st) => {
                const mode = stageState(st);
                const col = STAGE_COLORS[st];
                return (
                  <div
                    key={st}
                    style={{
                      textAlign: 'center',
                      padding: '7px 4px',
                      borderRadius: 8,
                      fontSize: 12,
                      fontWeight: 700,
                      background:
                        mode === 'pending'
                          ? 'var(--bg-elevated)'
                          : `color-mix(in srgb, ${col} ${mode === 'active' ? '26%' : '15%'}, transparent)`,
                      color: mode === 'pending' ? 'var(--text-muted)' : col,
                      border: mode === 'active' ? `1.5px solid ${col}` : '1.5px solid transparent',
                    }}
                  >
                    {st === 'F2L' && mode === 'active' ? `F2L (${liveCfop.f2lPairs}/4)` : st}
                  </div>
                );
              })}
            </div>

            <div className="row">
              <button type="button" className="btn btn-primary" onClick={onNewScramble}>
                <Shuffle size={15} /> 新規スクランブル
              </button>
              {phase === 'scrambling' && (
                <button type="button" className="btn" onClick={onSkipScramble}>
                  <Play size={15} /> スキップして開始
                </button>
              )}
              {!bt.connected && phase === 'scrambling' && (
                <button type="button" className="btn" onClick={onApplyVirtualScramble}>
                  <Sparkles size={15} /> 仮想スクランブル適用
                </button>
              )}
              <button type="button" className="btn" style={{ marginInlineStart: 'auto' }} onClick={onResetSolved}>
                <RotateCcw size={15} /> 完成状態リセット
              </button>
            </div>
          </section>

          <div className="kpi-grid">
            <div className="kpi-card">
              <span className="muted" style={{ fontSize: 11.5 }}>Best</span>
              <strong className="mono" style={{ fontSize: 20, color: '#f59e0b' }}>
                {best !== null ? formatTime(best) : '—'}
              </strong>
            </div>
            <div className="kpi-card">
              <span className="muted" style={{ fontSize: 11.5 }}>Ao5</span>
              <strong className="mono" style={{ fontSize: 20, color: '#3b82f6' }}>
                {ao5 !== null ? formatTime(ao5) : '—'}
              </strong>
            </div>
            <div className="kpi-card">
              <span className="muted" style={{ fontSize: 11.5 }}>Ao12</span>
              <strong className="mono" style={{ fontSize: 20, color: '#a855f7' }}>
                {ao12 !== null ? formatTime(ao12) : '—'}
              </strong>
            </div>
            <div className="kpi-card">
              <span className="muted" style={{ fontSize: 11.5 }}>Avg TPS</span>
              <strong className="mono" style={{ fontSize: 20, color: '#22c55e' }}>
                {solves.length > 0 ? meanTps(solves).toFixed(2) : '—'}
              </strong>
            </div>
          </div>

          {!bt.connected && <VirtualMovePad onMove={onVirtualMove} />}
        </div>

        {/* 3D Cube Column */}
        <section className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          <div className="cube-stage">
            <Cube3D
              facelets={facelets}
              lastAnimatedMove={lastAnimatedMove}
              gyroEnabled={gyroEnabled && bt.gyroActive}
              calibrationTrigger={calibrationTrigger}
            />
            <div className="cube-overlay">
              {bt.gyroActive && (
                <span className="pill" style={{ background: 'rgba(0,0,0,0.55)', color: '#4ade80' }}>
                  ジャイロ受信中
                </span>
              )}
              {phase === 'scrambling' && nextMove && (
                <span
                  className="mono"
                  style={{
                    fontSize: 24,
                    fontWeight: 900,
                    padding: '4px 12px',
                    borderRadius: 10,
                    background: hasMistake ? '#ef4444' : '#3b82f6',
                    color: '#fff',
                  }}
                >
                  {nextMove}
                </span>
              )}
            </div>
          </div>

          <div className="row-between">
            <label className="row" style={{ fontSize: 12.5, gap: 6, cursor: 'pointer' }}>
              <input
                type="checkbox"
                checked={gyroEnabled}
                onChange={(e) => onToggleGyro(e.target.checked)}
              />
              ジャイロ連動
            </label>
            <div className="row" style={{ gap: 6 }}>
              <button type="button" className="btn btn-sm" onClick={onCalibrateGyro}>
                <Crosshair size={13} /> 正面リセット
              </button>
              {bt.connected && (
                <button type="button" className="btn btn-sm" onClick={onSyncFacelets} title="盤面状態を再同期">
                  <RefreshCw size={13} />
                </button>
              )}
            </div>
          </div>
        </section>
      </div>

      {lastSolve && <CfopBreakdownCard solve={lastSolve} isPb={isNewPb && phase === 'finished'} />}
    </div>
  );
}
