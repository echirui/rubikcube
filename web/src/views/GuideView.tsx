import {
  CheckCircle2,
  Crosshair,
  Play,
  RefreshCw,
  RotateCcw,
  Shuffle,
  Sparkles,
  Wand2,
} from 'lucide-react';
import { Cube3D, type CubeMoveAnimation } from '../components/Cube3D';
import { MoveTrackerBar, TopLayerDiagram, VirtualMovePad } from '../components/SharedWidgets';
import type { BluetoothSnapshot } from '../bluetooth/ganWebBluetooth';
import {
  GAN_FACE_COLOR_HEX,
  STAGE_COLORS,
  frontColorName,
  getNextExpectedMove,
  getRecoveryMoves,
  japaneseViewFaceHint,
  map_gan_state_to_view,
  moveJapaneseInstruction,
  physicalGanFaceForView,
  type CfopGuidePlan,
  type CfopStage,
  type FaceSymbol,
  type ScrambleTrackerState,
} from '../wasm/cubeEngine';

interface GuideViewProps {
  facelets: string;
  lastAnimatedMove: CubeMoveAnimation | null;
  bt: BluetoothSnapshot;
  gyroEnabled: boolean;
  onToggleGyro: (v: boolean) => void;
  calibrationTrigger: number;
  onCalibrateGyro: () => void;
  onSyncFacelets: () => void;
  plan: CfopGuidePlan;
  stepTracker: ScrambleTrackerState | null;
  isScrambling: boolean;
  scrambleTracker: ScrambleTrackerState;
  activeYRot: number;
  onStartScramble: () => void;
  onFinishScrambleToGuide: () => void;
  onApplyVirtualScramble: () => void;
  onRecompute: () => void;
  onResetSolved: () => void;
  onVirtualGuideMove: (viewMove: string) => void;
}

const STAGES: CfopStage[] = ['Cross', 'F2L', 'OLL', 'PLL'];
const LEGEND_FACES: FaceSymbol[] = ['U', 'D', 'F', 'B', 'R', 'L'];

export function GuideView(props: GuideViewProps) {
  const {
    facelets,
    lastAnimatedMove,
    bt,
    gyroEnabled,
    onToggleGyro,
    calibrationTrigger,
    onCalibrateGyro,
    onSyncFacelets,
    plan,
    stepTracker,
    isScrambling,
    scrambleTracker,
    activeYRot,
    onStartScramble,
    onFinishScrambleToGuide,
    onApplyVirtualScramble,
    onRecompute,
    onResetSolved,
    onVirtualGuideMove,
  } = props;

  const frontColor = frontColorName(activeYRot);
  const currentStep = plan.currentStep ?? null;

  const activeNextMove = isScrambling
    ? getNextExpectedMove(scrambleTracker)
    : stepTracker && !plan.isSolved
      ? getNextExpectedMove(stepTracker)
      : null;

  const activeHasMistake = isScrambling
    ? getRecoveryMoves(scrambleTracker).length > 0
    : stepTracker
      ? getRecoveryMoves(stepTracker).length > 0
      : false;

  const badgeColor = activeHasMistake
    ? '#ef4444'
    : isScrambling
      ? '#3b82f6'
      : STAGE_COLORS[plan.activeStage];

  const visualStageState = (st: CfopStage): 'pending' | 'active' | 'done' => {
    if (plan.isSolved) return 'done';
    const ci = STAGES.indexOf(plan.activeStage);
    const i = STAGES.indexOf(st);
    if (i < ci) return 'done';
    if (i === ci) return 'active';
    return 'pending';
  };

  return (
    <div className="page-stack">
      {/* 1. Dynamic Orientation & Color Legend */}
      <section className="card" style={{ padding: 13 }}>
        <div className="row-between" style={{ marginBlockEnd: 8 }}>
          <strong style={{ fontSize: 13.5 }}>
            現在の基準：下＝白 / 上＝黄 / 正面＝{frontColor}（F2LはB面不使用・持ち替え対応 / 1-Look全57 OLL）
          </strong>
          <button type="button" className="btn btn-sm" onClick={onRecompute}>
            <RefreshCw size={13} /> 再計算
          </button>
        </div>
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(105px, 1fr))', gap: 6 }}>
          {LEGEND_FACES.map((vf) => {
            const ganFace = physicalGanFaceForView(vf, activeYRot);
            return (
              <div
                key={vf}
                className="row"
                style={{
                  gap: 6,
                  padding: '4px 8px',
                  borderRadius: 7,
                  background: 'var(--bg-elevated)',
                  fontSize: 12,
                }}
              >
                <span
                  style={{
                    inlineSize: 13,
                    blockSize: 13,
                    borderRadius: 3,
                    background: GAN_FACE_COLOR_HEX[ganFace],
                    border: '1px solid rgba(0,0,0,0.4)',
                    flexShrink: 0,
                  }}
                />
                <strong className="mono">{vf}</strong>
                <span className="muted" style={{ fontSize: 11.5 }}>
                  {japaneseViewFaceHint(vf, activeYRot)}
                </span>
              </div>
            );
          })}
        </div>
      </section>

      {/* 2. Scramble Tracker OR 4-Stage Progress Bar */}
      {isScrambling ? (
        <MoveTrackerBar
          tracker={scrambleTracker}
          title="スクランブルガイド（完了すると自動で白クロスガイドが始まります）"
          accentColor="#3b82f6"
        />
      ) : (
        <div className="stage-strip">
          {STAGES.map((st, idx) => {
            const mode = visualStageState(st);
            const col = STAGE_COLORS[st];
            const label =
              st === 'Cross'
                ? '1. 白クロス'
                : st === 'F2L'
                  ? `2. F2L (${plan.f2lSolvedSlots}/4)`
                  : st === 'OLL'
                    ? '3. 1-Look OLL'
                    : '4. PLL';
            return (
              <div
                key={`${st}-${idx}`}
                style={{
                  textAlign: 'center',
                  padding: '9px 6px',
                  borderRadius: 9,
                  fontSize: 12.5,
                  fontWeight: 700,
                  background:
                    mode === 'pending'
                      ? 'var(--bg-surface)'
                      : `color-mix(in srgb, ${col} ${mode === 'active' ? '24%' : '14%'}, transparent)`,
                  color: mode === 'pending' ? 'var(--text-muted)' : col,
                  border: mode === 'active' ? `1.5px solid ${col}` : '1px solid var(--border)',
                }}
              >
                {label}
              </div>
            );
          })}
        </div>
      )}

      {/* 3. Main Split: Active Step Guide + Unified 3D Cube */}
      <div className="split-2">
        <div style={{ display: 'flex', flexDirection: 'column', gap: 14, minInlineSize: 0 }}>
          {isScrambling ? (
            <section className="card" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
              <div className="row">
                <span className="pill" style={{ background: 'rgba(59,130,246,0.2)', color: '#60a5fa' }}>
                  スクランブル中
                </span>
                <span className="muted" style={{ fontSize: 13 }}>
                  白を下面に持ったまま手順通りに崩してください
                </span>
              </div>
              {activeNextMove && (
                <NextMoveCallout
                  move={activeNextMove}
                  yRot={activeYRot}
                  accent="#3b82f6"
                  hasMistake={activeHasMistake}
                  helper="20手完了すると自動で「白クロス → F2L → OLL → PLL」ガイドに切り替わります。"
                />
              )}
            </section>
          ) : plan.isSolved ? (
            <section className="card" style={{ textAlign: 'center', paddingBlock: 32 }}>
              <CheckCircle2 size={52} color="#22c55e" style={{ marginBlockEnd: 10 }} />
              <h2 style={{ margin: '0 0 8px' }}>キューブ完成！</h2>
              <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>
                「スクランブル開始」を押して手順通りに崩すか、キューブを自由に回すと白クロス → F2L → 1-Look OLL → PLL のガイドが始まります。
              </p>
            </section>
          ) : currentStep ? (
            <section className="card" style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
              <div className="row-between">
                <div className="row" style={{ gap: 10 }}>
                  <span
                    className="pill"
                    style={{
                      background: `color-mix(in srgb, ${STAGE_COLORS[currentStep.stage]} 22%, transparent)`,
                      color: STAGE_COLORS[currentStep.stage],
                    }}
                  >
                    {currentStep.stage}
                  </span>
                  <div>
                    <div style={{ fontSize: 17, fontWeight: 750 }}>{currentStep.title}</div>
                    {currentStep.caseName && (
                      <div style={{ fontSize: 12.5, fontWeight: 650, color: STAGE_COLORS[currentStep.stage] }}>
                        {currentStep.caseName}
                      </div>
                    )}
                  </div>
                </div>
                {(currentStep.stage === 'OLL' || currentStep.stage === 'PLL') && (
                  <TopLayerDiagram
                    facelets={map_gan_state_to_view(facelets, currentStep.yRotation)}
                    whiteBottomYRot={currentStep.yRotation}
                    size={64}
                  />
                )}
              </div>

              {currentStep.rotationPrompt && (
                <div
                  style={{
                    padding: 12,
                    borderRadius: 10,
                    background: 'rgba(249,115,22,0.16)',
                    border: '1.5px solid rgba(249,115,22,0.55)',
                    display: 'flex',
                    flexDirection: 'column',
                    gap: 3,
                  }}
                >
                  <span style={{ fontSize: 11.5, fontWeight: 800, color: '#fb923c' }}>
                    持ち替え指示（B面を使わずに手前で回します）
                  </span>
                  <strong style={{ fontSize: 15 }}>{currentStep.rotationPrompt}</strong>
                </div>
              )}

              <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>
                {currentStep.subtitle}
              </p>

              {activeNextMove && (
                <NextMoveCallout
                  move={activeNextMove}
                  yRot={currentStep.yRotation}
                  accent={STAGE_COLORS[currentStep.stage]}
                  hasMistake={activeHasMistake}
                  helper={
                    activeHasMistake
                      ? '戻したら元のガイドに復帰します（または「再計算」で現在盤面からやり直し）'
                      : `白を下・${frontColorName(currentStep.yRotation)}を正面に持った状態で回してください`
                  }
                />
              )}

              {stepTracker && (
                <MoveTrackerBar
                  tracker={stepTracker}
                  title={`このステップの手順（全 ${currentStep.userMoves.length} 手）`}
                  accentColor={STAGE_COLORS[currentStep.stage]}
                />
              )}
            </section>
          ) : null}

          <div className="row">
            <button type="button" className="btn btn-primary" onClick={onStartScramble}>
              <Shuffle size={15} /> {isScrambling ? '新規スクランブル' : 'スクランブル開始'}
            </button>
            {isScrambling ? (
              <>
                <button type="button" className="btn" onClick={onFinishScrambleToGuide}>
                  <Play size={15} /> ガイドへ進む
                </button>
                {!bt.connected && (
                  <button type="button" className="btn" onClick={onApplyVirtualScramble}>
                    <Sparkles size={15} /> 仮想スクランブル適用
                  </button>
                )}
              </>
            ) : (
              <button type="button" className="btn" onClick={onRecompute}>
                <Wand2 size={15} /> 現在盤面から再計算
              </button>
            )}
            <button type="button" className="btn" style={{ marginInlineStart: 'auto' }} onClick={onResetSolved}>
              <RotateCcw size={15} /> 完成リセット
            </button>
          </div>

          {!bt.connected && (
            <VirtualMovePad
              onMove={onVirtualGuideMove}
              whiteBottomYRot={activeYRot}
              title={`仮想キューブ操作（現在の正面＝${frontColor}基準・未接続時のテスト用）`}
            />
          )}
        </div>

        {/* 3D Cube (Unified orientation with Timer & Solve) */}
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
              {activeNextMove && (
                <span
                  className="mono"
                  style={{
                    fontSize: 24,
                    fontWeight: 900,
                    padding: '4px 12px',
                    borderRadius: 10,
                    background: badgeColor,
                    color: '#fff',
                  }}
                >
                  {activeNextMove}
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

      {/* 4. Full Remaining Roadmap */}
      {!isScrambling && plan.allRemainingSteps.length > 0 && (
        <section className="card" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
          <div className="row-between">
            <strong>完成までの CFOP 手順一覧（残り {plan.allRemainingSteps.length} ステップ）</strong>
            <span className="mono muted" style={{ fontSize: 12.5 }}>
              合計 {plan.allRemainingSteps.reduce((acc, s) => acc + s.userMoves.length, 0)} 手
            </span>
          </div>
          {plan.allRemainingSteps.map((st, idx) => {
            const isCur = idx === 0;
            const col = STAGE_COLORS[st.stage];
            return (
              <div
                key={`${st.id}-${idx}`}
                style={{
                  display: 'flex',
                  alignItems: 'flex-start',
                  gap: 10,
                  padding: 10,
                  borderRadius: 9,
                  background: isCur
                    ? `color-mix(in srgb, ${col} 12%, transparent)`
                    : 'var(--bg-elevated)',
                  border: isCur ? `1px solid color-mix(in srgb, ${col} 50%, transparent)` : '1px solid transparent',
                }}
              >
                <span
                  className="pill"
                  style={{
                    minInlineSize: 52,
                    justifyContent: 'center',
                    background: `color-mix(in srgb, ${col} 22%, transparent)`,
                    color: col,
                  }}
                >
                  {st.stage}
                </span>
                <div style={{ flex: 1, minInlineSize: 0 }}>
                  <div style={{ fontSize: 13.5, fontWeight: isCur ? 750 : 600 }}>
                    {st.title}{' '}
                    {st.caseName && <span className="muted" style={{ fontWeight: 400 }}>— {st.caseName}</span>}
                  </div>
                  <div className="mono" style={{ fontSize: 12, marginBlockStart: 3, color: isCur ? 'var(--text-primary)' : 'var(--text-muted)' }}>
                    {st.rotationPrompt ? `[${st.rotationPrompt}]  ` : ''}
                    {st.userMoves.join(' ')}
                  </div>
                </div>
                <span className="mono muted" style={{ fontSize: 12, flexShrink: 0 }}>
                  {st.userMoves.length}手
                </span>
              </div>
            );
          })}
        </section>
      )}
    </div>
  );
}

function NextMoveCallout({
  move,
  yRot,
  accent,
  hasMistake,
  helper,
}: {
  move: string;
  yRot: number;
  accent: string;
  hasMistake: boolean;
  helper: string;
}) {
  const col = hasMistake ? '#ef4444' : accent;
  return (
    <div
      className="row"
      style={{
        gap: 14,
        padding: 12,
        borderRadius: 11,
        background: 'var(--bg-elevated)',
      }}
    >
      <div
        className="mono"
        style={{
          minInlineSize: 68,
          minBlockSize: 54,
          display: 'grid',
          placeItems: 'center',
          fontSize: 32,
          fontWeight: 900,
          borderRadius: 11,
          background: `color-mix(in srgb, ${col} 22%, transparent)`,
          border: `2px solid ${col}`,
          color: col,
        }}
      >
        {move}
      </div>
      <div>
        <div style={{ fontSize: 11.5, fontWeight: 700, color: hasMistake ? '#f87171' : 'var(--text-muted)' }}>
          {hasMistake ? '間違いを戻す手順' : '次に回す面'}
        </div>
        <div style={{ fontSize: 16, fontWeight: 750 }}>{moveJapaneseInstruction(move, yRot)}</div>
        <div className="muted" style={{ fontSize: 12 }}>{helper}</div>
      </div>
    </div>
  );
}
