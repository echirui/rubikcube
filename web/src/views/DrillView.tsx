import { useMemo, useState } from 'react';
import { Dices, RotateCcw } from 'lucide-react';
import { Cube3D, type CubeMoveAnimation } from '../components/Cube3D';
import { LiveStopwatch, MoveTrackerBar, TopLayerDiagram, VirtualMovePad } from '../components/SharedWidgets';
import type { BluetoothSnapshot } from '../bluetooth/ganWebBluetooth';
import type { AlgorithmInfo, ScrambleTrackerState } from '../wasm/cubeEngine';
import { formatTime, formatTimePrecise, type DrillAttempt } from '../store/storage';

export type DrillMode = 'direct' | 'withSetup';
export type DrillPhase = 'setup' | 'ready' | 'executing' | 'completed';

interface DrillViewProps {
  algorithms: AlgorithmInfo[];
  selectedCategory: 'PLL' | 'OLL' | 'F2L';
  onSelectCategory: (cat: 'PLL' | 'OLL' | 'F2L') => void;
  selectedAlg: AlgorithmInfo;
  onSelectAlg: (alg: AlgorithmInfo) => void;
  mode: DrillMode;
  onModeChange: (m: DrillMode) => void;
  phase: DrillPhase;
  setupTracker: ScrambleTrackerState | null;
  execTracker: ScrambleTrackerState;
  elapsedMs: number;
  drillStartPerfMs: number | null;
  mistakes: number;
  autoRandom: boolean;
  onAutoRandomChange: (v: boolean) => void;
  onPickRandom: () => void;
  onResetDrill: () => void;
  attempts: DrillAttempt[];
  facelets: string;
  lastAnimatedMove: CubeMoveAnimation | null;
  bt: BluetoothSnapshot;
  gyroEnabled: boolean;
  calibrationTrigger: number;
  onVirtualMove: (mv: string) => void;
}

export function DrillView(props: DrillViewProps) {
  const {
    algorithms,
    selectedCategory,
    onSelectCategory,
    selectedAlg,
    onSelectAlg,
    mode,
    onModeChange,
    phase,
    setupTracker,
    execTracker,
    elapsedMs,
    drillStartPerfMs,
    mistakes,
    autoRandom,
    onAutoRandomChange,
    onPickRandom,
    onResetDrill,
    attempts,
    facelets,
    lastAnimatedMove,
    bt,
    gyroEnabled,
    calibrationTrigger,
    onVirtualMove,
  } = props;

  const [query, setQuery] = useState('');

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    return algorithms.filter((a) => {
      if (a.category !== selectedCategory) return false;
      if (!q) return true;
      return (
        a.name.toLowerCase().includes(q) ||
        a.group.toLowerCase().includes(q) ||
        a.notation.toLowerCase().includes(q)
      );
    });
  }, [algorithms, selectedCategory, query]);

  const caseAttempts = useMemo(
    () => attempts.filter((a) => a.algorithmId === selectedAlg.id),
    [attempts, selectedAlg.id],
  );
  const caseBest = caseAttempts.length > 0 ? Math.min(...caseAttempts.map((a) => a.durationMs)) : null;
  const caseAvg5 =
    caseAttempts.length >= 5
      ? Math.round(caseAttempts.slice(0, 5).reduce((s, a) => s + a.durationMs, 0) / 5)
      : null;

  const bestById = useMemo(() => {
    const map = new Map<string, number>();
    for (const a of attempts) {
      const prev = map.get(a.algorithmId);
      if (prev === undefined || a.durationMs < prev) map.set(a.algorithmId, a.durationMs);
    }
    return map;
  }, [attempts]);

  const curMovesDone = phase === 'completed' ? selectedAlg.moves.length : execTracker.currentIndex;
  const curTps = elapsedMs > 20 ? (curMovesDone / (elapsedMs / 1000)).toFixed(2) : '—';

  return (
    <div className="page-stack">
      <div className="drill-layout">
        {/* Left Catalog */}
        <aside className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          <div className="segmented" style={{ inlineSize: '100%' }}>
            {(['PLL', 'OLL', 'F2L'] as const).map((cat) => (
              <button
                key={cat}
                type="button"
                style={{ flex: 1 }}
                className={selectedCategory === cat ? 'active' : ''}
                onClick={() => onSelectCategory(cat)}
              >
                {cat}
              </button>
            ))}
          </div>

          <input
            className="input"
            placeholder="手順名・グループで検索"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
          />

          <div className="alg-list">
            {filtered.map((alg) => {
              const pb = bestById.get(alg.id);
              return (
                <button
                  key={alg.id}
                  type="button"
                  className={`alg-row ${alg.id === selectedAlg.id ? 'selected' : ''}`}
                  onClick={() => onSelectAlg(alg)}
                >
                  <TopLayerDiagram facelets={alg.caseFacelets} size={46} whiteBottomYRot={0} />
                  <div style={{ minInlineSize: 0, flex: 1 }}>
                    <div style={{ fontSize: 13, fontWeight: 650 }}>{alg.name}</div>
                    <div className="muted" style={{ fontSize: 11 }}>{alg.group}</div>
                    <div className="row" style={{ gap: 8, marginBlockStart: 2 }}>
                      <span className="muted" style={{ fontSize: 11 }}>{alg.moves.length}手</span>
                      {pb !== undefined && (
                        <span className="mono" style={{ fontSize: 11, fontWeight: 700, color: '#f59e0b' }}>
                          PB {formatTime(pb)}s
                        </span>
                      )}
                    </div>
                  </div>
                </button>
              );
            })}
          </div>
        </aside>

        {/* Right Practice Stage */}
        <div style={{ display: 'flex', flexDirection: 'column', gap: 14, minInlineSize: 0 }}>
          <section className="card">
            <div className="row-between" style={{ alignItems: 'flex-start' }}>
              <div className="row" style={{ gap: 14 }}>
                <TopLayerDiagram facelets={selectedAlg.caseFacelets} size={76} whiteBottomYRot={0} />
                <div>
                  <div className="row" style={{ gap: 8 }}>
                    <h2 style={{ margin: 0, fontSize: 20 }}>{selectedAlg.name}</h2>
                    <span className="pill" style={{ background: 'color-mix(in srgb, var(--accent) 18%, transparent)', color: 'var(--accent)' }}>
                      {selectedAlg.group}
                    </span>
                  </div>
                  <p className="muted" style={{ margin: '4px 0', fontSize: 13 }}>{selectedAlg.tip}</p>
                  <div className="mono muted" style={{ fontSize: 12 }}>標準手順: {selectedAlg.notation}</div>
                </div>
              </div>

              <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: 8 }}>
                <div className="segmented">
                  <button
                    type="button"
                    className={mode === 'direct' ? 'active' : ''}
                    onClick={() => onModeChange('direct')}
                  >
                    手順スピード練習
                  </button>
                  <button
                    type="button"
                    className={mode === 'withSetup' ? 'active' : ''}
                    onClick={() => onModeChange('withSetup')}
                  >
                    セットアップ付き実践
                  </button>
                </div>
                <div className="row" style={{ gap: 8 }}>
                  <label className="row" style={{ fontSize: 12, gap: 5, cursor: 'pointer' }}>
                    <input
                      type="checkbox"
                      checked={autoRandom}
                      onChange={(e) => onAutoRandomChange(e.target.checked)}
                    />
                    連続ランダム
                  </label>
                  <button type="button" className="btn btn-sm" onClick={onPickRandom}>
                    <Dices size={14} /> ランダム
                  </button>
                  <button type="button" className="btn btn-sm" onClick={onResetDrill}>
                    <RotateCcw size={14} /> リトライ
                  </button>
                </div>
              </div>
            </div>
          </section>

          {phase === 'setup' && setupTracker ? (
            <MoveTrackerBar
              tracker={setupTracker}
              title="ステップ1: ケースのセットアップ手順（逆手順で盤面を作る）"
              accentColor="#f97316"
            />
          ) : (
            <MoveTrackerBar
              tracker={execTracker}
              title={
                phase === 'completed'
                  ? 'クリア！そのまま1手目を回すと次の反復が始まります'
                  : '手順を実行してください（1手目で自動計測スタート）'
              }
              accentColor="#22c55e"
            />
          )}

          <div className="split-2">
            <section className="card" style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
              <LiveStopwatch
                mode={
                  phase === 'executing'
                    ? 'solving'
                    : phase === 'completed'
                      ? 'finished'
                      : 'idle'
                }
                startPerfMs={drillStartPerfMs}
                staticMs={elapsedMs}
                precise
                style={{ fontSize: 54, color: phase === 'completed' ? '#22c55e' : 'var(--text-primary)' }}
              />

              <div className="row" style={{ justifyContent: 'space-around' }}>
                <div style={{ textAlign: 'center' }}>
                  <div className="muted" style={{ fontSize: 11.5 }}>今回 TPS</div>
                  <strong className="mono">{curTps}</strong>
                </div>
                <div style={{ textAlign: 'center' }}>
                  <div className="muted" style={{ fontSize: 11.5 }}>ミス回数</div>
                  <strong className="mono">{mistakes}</strong>
                </div>
                <div style={{ textAlign: 'center' }}>
                  <div className="muted" style={{ fontSize: 11.5 }}>自己ベスト</div>
                  <strong className="mono">{caseBest !== null ? formatTimePrecise(caseBest) : '—'}</strong>
                </div>
                <div style={{ textAlign: 'center' }}>
                  <div className="muted" style={{ fontSize: 11.5 }}>直近5回平均</div>
                  <strong className="mono">{caseAvg5 !== null ? formatTimePrecise(caseAvg5) : '—'}</strong>
                </div>
              </div>

              {!bt.connected && <VirtualMovePad onMove={onVirtualMove} />}

              {caseAttempts.length > 0 && (
                <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                  <div className="muted" style={{ fontSize: 12, fontWeight: 600 }}>この手順の直近記録</div>
                  {caseAttempts.slice(0, 6).map((att) => (
                    <div
                      key={att.id}
                      className="row-between"
                      style={{ padding: '6px 10px', borderRadius: 7, background: 'var(--bg-elevated)', fontSize: 12.5 }}
                    >
                      <div className="row" style={{ gap: 10 }}>
                        <strong className="mono">{formatTimePrecise(att.durationMs)}s</strong>
                        <span style={{ color: '#22c55e' }}>
                          {((att.moveCount / Math.max(1, att.durationMs)) * 1000).toFixed(2)} TPS
                        </span>
                        {att.mistakes > 0 && <span style={{ color: '#f87171' }}>ミス {att.mistakes}</span>}
                      </div>
                      <span className="muted" style={{ fontSize: 11 }}>
                        {new Date(att.dateIso).toLocaleTimeString()}
                      </span>
                    </div>
                  ))}
                </div>
              )}
            </section>

            <section className="card">
              <div className="cube-stage">
                <Cube3D
                  facelets={facelets}
                  lastAnimatedMove={lastAnimatedMove}
                  gyroEnabled={gyroEnabled && bt.gyroActive}
                  calibrationTrigger={calibrationTrigger}
                  height={280}
                />
              </div>
            </section>
          </div>
        </div>
      </div>
    </div>
  );
}
