import { useEffect, useId, useRef, useState, type CSSProperties } from 'react';
import { AlertTriangle, CheckCircle2, RefreshCw } from 'lucide-react';
import {
  GAN_FACE_COLOR_HEX,
  GAN_FACE_JP_COLOR,
  STAGE_COLORS,
  getRecoveryMoves,
  isTrackerCompleted,
  physicalGanFaceForView,
  type FaceSymbol,
  type ScrambleTrackerState,
} from '../wasm/cubeEngine';
import { formatTime, formatTimePrecise, type SolveRecord } from '../store/storage';

// MARK: - Zero-Re-render 60fps Live Stopwatch

interface LiveStopwatchProps {
  mode: 'idle' | 'inspection' | 'solving' | 'finished';
  startPerfMs: number | null;
  staticMs: number;
  precise?: boolean;
  className?: string;
  style?: CSSProperties;
}

export function LiveStopwatch({
  mode,
  startPerfMs,
  staticMs,
  precise = false,
  className = 'timer-digits',
  style,
}: LiveStopwatchProps) {
  const elRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const el = elRef.current;
    if (!el) return;

    if ((mode !== 'solving' && mode !== 'inspection') || startPerfMs === null) {
      el.textContent = mode === 'idle' ? (precise ? formatTimePrecise(0) : '0.00') : formatTimePrecise(staticMs);
      return;
    }

    let rafId = 0;
    const tick = () => {
      if (document.hidden) {
        rafId = 0;
        return;
      }
      const elapsed = Math.max(0, performance.now() - startPerfMs);
      if (mode === 'inspection') {
        const sec = elapsed / 1000;
        el.textContent = `${sec.toFixed(1)}s`;
        el.style.color = sec > 15 ? '#ef4444' : '#f59e0b';
      } else {
        el.textContent = precise ? formatTimePrecise(Math.round(elapsed)) : formatTime(Math.round(elapsed));
      }
      rafId = requestAnimationFrame(tick);
    };

    const onVis = () => {
      if (!document.hidden && rafId === 0) {
        rafId = requestAnimationFrame(tick);
      }
    };
    document.addEventListener('visibilitychange', onVis);
    rafId = requestAnimationFrame(tick);

    return () => {
      cancelAnimationFrame(rafId);
      document.removeEventListener('visibilitychange', onVis);
    };
  }, [mode, startPerfMs, staticMs, precise]);

  const initialText =
    mode === 'idle'
      ? precise
        ? formatTimePrecise(0)
        : '0.00'
      : mode === 'inspection'
        ? '0.0s'
        : mode === 'solving'
          ? precise
            ? formatTimePrecise(staticMs)
            : formatTime(staticMs)
          : formatTimePrecise(staticMs);

  return (
    <div ref={elRef} className={className} style={style}>
      {initialText}
    </div>
  );
}

// MARK: - Move Tracker Bar (Scramble & Drill & Guide)

interface MoveTrackerBarProps {
  tracker: ScrambleTrackerState;
  title: string;
  accentColor?: string;
}

export function MoveTrackerBar({ tracker, title, accentColor = '#3b82f6' }: MoveTrackerBarProps) {
  const completed = isTrackerCompleted(tracker);
  const recovery = getRecoveryMoves(tracker);
  const hasMistake = recovery.length > 0;

  return (
    <section className="card">
      <div className="row-between">
        <div className="row" style={{ gap: 7 }}>
          {hasMistake ? (
            <AlertTriangle size={17} color="#ef4444" />
          ) : completed ? (
            <CheckCircle2 size={17} color="#22c55e" />
          ) : (
            <RefreshCw size={16} color={accentColor} />
          )}
          <strong style={{ fontSize: 14.5, color: hasMistake ? '#f87171' : undefined }}>{title}</strong>
        </div>

        {completed ? (
          <span className="pill" style={{ background: 'rgba(34,197,94,0.18)', color: '#22c55e' }}>
            完了
          </span>
        ) : hasMistake ? (
          <div className="row" style={{ gap: 6 }}>
            <span style={{ fontSize: 12.5, fontWeight: 700, color: '#f87171' }}>戻し手順:</span>
            {recovery.map((m, i) => (
              <span
                key={`${m}-${i}`}
                className="mono"
                style={{
                  padding: '3px 9px',
                  borderRadius: 6,
                  background: 'rgba(239,68,68,0.22)',
                  color: '#f87171',
                  fontWeight: 800,
                }}
              >
                {m}
              </span>
            ))}
          </div>
        ) : (
          <span className="mono muted" style={{ fontSize: 13 }}>
            {Math.min(tracker.currentIndex, tracker.targetMoves.length)} / {tracker.targetMoves.length}
          </span>
        )}
      </div>

      <div className="moves-grid">
        {tracker.targetMoves.map((mv, idx) => {
          const isDone = idx < tracker.currentIndex;
          const isCurrent = idx === tracker.currentIndex && !completed;
          const isHalf = isCurrent && tracker.halfTurnCompleted !== null;
          let cls = 'move-chip';
          if (isDone) cls += ' done';
          else if (isCurrent) cls += hasMistake ? ' current mistake' : ' current';

          return (
            <div
              key={`${mv}-${idx}`}
              className={cls}
              style={
                isCurrent && !hasMistake
                  ? {
                      borderColor: accentColor,
                      background: `color-mix(in srgb, ${accentColor} 22%, transparent)`,
                    }
                  : undefined
              }
            >
              {mv}
              {isHalf && <span className="half-badge">1/2</span>}
            </div>
          );
        })}
      </div>
    </section>
  );
}

// MARK: - 2D Top-Layer Pattern Diagram (OLL / PLL / F2L)

interface TopLayerDiagramProps {
  facelets: string;
  size?: number;
  /** When set (0..3), interprets `facelets` as White-Bottom rotated view and maps back to real GAN colors */
  whiteBottomYRot?: number;
}

export function TopLayerDiagram({ facelets, size = 64, whiteBottomYRot }: TopLayerDiagramProps) {
  const cell = Math.round(size * 0.24);
  const strip = Math.max(5, Math.round(size * 0.09));
  const gap = Math.max(2, Math.round(size * 0.03));

  const colorAt = (idx: number): string => {
    const ch = (facelets[idx] || 'U') as FaceSymbol;
    const phys = whiteBottomYRot !== undefined ? physicalGanFaceForView(ch, whiteBottomYRot) : ch;
    return GAN_FACE_COLOR_HEX[phys] || '#ccc';
  };

  const sticker = (idx: number, w: number, h: number, key: string) => (
    <div
      key={key}
      style={{
        inlineSize: w,
        blockSize: h,
        borderRadius: Math.max(2, Math.min(w, h) * 0.18),
        background: colorAt(idx),
        border: '1px solid rgba(0,0,0,0.4)',
      }}
    />
  );

  return (
    <div
      style={{
        display: 'inline-flex',
        flexDirection: 'column',
        gap,
        padding: 4,
        borderRadius: 8,
        background: 'rgba(0,0,0,0.38)',
        flexShrink: 0,
      }}
      aria-hidden="true"
    >
      <div style={{ display: 'flex', gap }}>
        <div style={{ inlineSize: strip, blockSize: strip }} />
        {sticker(47, cell, strip, 'b0')}
        {sticker(46, cell, strip, 'b1')}
        {sticker(45, cell, strip, 'b2')}
        <div style={{ inlineSize: strip, blockSize: strip }} />
      </div>
      {[0, 1, 2].map((r) => (
        <div key={r} style={{ display: 'flex', gap }}>
          {sticker(36 + r, strip, cell, `l${r}`)}
          {[0, 1, 2].map((c) => sticker(r * 3 + c, cell, cell, `u${r}${c}`))}
          {sticker(11 - r, strip, cell, `r${r}`)}
        </div>
      ))}
      <div style={{ display: 'flex', gap }}>
        <div style={{ inlineSize: strip, blockSize: strip }} />
        {sticker(18, cell, strip, 'f0')}
        {sticker(19, cell, strip, 'f1')}
        {sticker(20, cell, strip, 'f2')}
        <div style={{ inlineSize: strip, blockSize: strip }} />
      </div>
    </div>
  );
}

// MARK: - CFOP Breakdown Card

export function CfopBreakdownCard({ solve, isPb }: { solve: SolveRecord; isPb?: boolean }) {
  const total = Math.max(1, solve.durationMs);
  return (
    <section className="card" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
      <div className="row-between">
        <div className="row">
          <strong>CFOP ステップ分析</strong>
          <span className="pill" style={{ background: 'var(--bg-elevated)', color: 'var(--text-muted)' }}>
            Cross: {GAN_FACE_JP_COLOR[solve.cfop.crossFace]} ({solve.cfop.crossFace})
          </span>
        </div>
        <span className="mono" style={{ fontSize: 13.5, fontWeight: 700, color: isPb ? '#f59e0b' : undefined }}>
          合計 {formatTimePrecise(solve.durationMs)}s / {solve.cfop.totalMoves}手 / {solve.cfop.totalTps.toFixed(2)} TPS
        </span>
      </div>

      {/* Stacked proportion bar */}
      <div style={{ display: 'flex', gap: 3, blockSize: 12 }}>
        {solve.cfop.stages.map((st) => {
          const pct = Math.max(2, (st.durationMs / total) * 100);
          return (
            <div
              key={st.stage}
              style={{
                flexBasis: `${pct}%`,
                flexGrow: 1,
                background: STAGE_COLORS[st.stage],
                borderRadius: 4,
              }}
              title={`${st.stage}: ${(st.durationMs / 1000).toFixed(2)}s`}
            />
          );
        })}
      </div>

      <div className="cfop-grid">
        {solve.cfop.stages.map((st) => (
          <div
            key={st.stage}
            style={{
              padding: 10,
              borderRadius: 10,
              background: `color-mix(in srgb, ${STAGE_COLORS[st.stage]} 11%, transparent)`,
              display: 'flex',
              flexDirection: 'column',
              gap: 5,
            }}
          >
            <div className="row-between">
              <div className="row" style={{ gap: 6 }}>
                <span
                  style={{
                    inlineSize: 8,
                    blockSize: 8,
                    borderRadius: '50%',
                    background: STAGE_COLORS[st.stage],
                  }}
                />
                <strong style={{ fontSize: 13 }}>{st.stage}</strong>
              </div>
              <span className="mono" style={{ fontSize: 13, fontWeight: 700 }}>
                {(st.durationMs / 1000).toFixed(2)}s
              </span>
            </div>
            <div className="row-between muted" style={{ fontSize: 11.5 }}>
              <span>{st.moveCount} 手</span>
              <span>{st.tps.toFixed(1)} TPS</span>
            </div>
            <div className="mono muted" style={{ fontSize: 11, wordBreak: 'break-word' }}>
              {st.moves.length === 0 ? 'スキップ' : st.moves.join(' ')}
            </div>
          </div>
        ))}
      </div>
    </section>
  );
}

// MARK: - Virtual Cube Move Pad

interface VirtualMovePadProps {
  onMove: (move: string) => void;
  title?: string;
  /** Optional yRot (0..3) to label faces in White-Bottom rotated coordinates */
  whiteBottomYRot?: number;
}

export function VirtualMovePad({ onMove, title, whiteBottomYRot }: VirtualMovePadProps) {
  const faces: FaceSymbol[] = ['U', 'R', 'F', 'D', 'L', 'B'];
  return (
    <div className="card" style={{ padding: 12 }}>
      <div className="muted" style={{ fontSize: 12, marginBlockEnd: 8 }}>
        {title || '仮想キューブ操作（未接続時のテスト用）'}
      </div>
      <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
        {faces.map((f) => {
          const phys = whiteBottomYRot !== undefined ? physicalGanFaceForView(f, whiteBottomYRot) : f;
          return (
            <div key={f} style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 4 }}>
              <span style={{ fontSize: 11, color: 'var(--text-muted)' }}>{GAN_FACE_JP_COLOR[phys]}</span>
              <button type="button" className="btn btn-sm mono" onClick={() => onMove(f)}>
                {f}
              </button>
              <button type="button" className="btn btn-sm mono" onClick={() => onMove(`${f}'`)}>
                {f}&apos;
              </button>
            </div>
          );
        })}
      </div>
    </div>
  );
}

// MARK: - Native <dialog> Modal for Manual MAC Entry (Modern Web Guidance compliant)

interface MacDialogProps {
  open: boolean;
  deviceName: string;
  initialMac: string;
  onConfirm: (mac: string) => void;
  onCancel: () => void;
}

export function MacAddressDialog({ open, deviceName, initialMac, onConfirm, onCancel }: MacDialogProps) {
  const dialogRef = useRef<HTMLDialogElement | null>(null);
  const titleId = useId();
  const [value, setValue] = useState(initialMac);

  useEffect(() => {
    setValue(initialMac);
  }, [initialMac, open]);

  useEffect(() => {
    const dlg = dialogRef.current;
    if (!dlg) return;
    if (open && !dlg.open) {
      dlg.showModal();
    } else if (!open && dlg.open) {
      dlg.close();
    }
  }, [open]);

  return (
    <dialog
      ref={dialogRef}
      className="app-dialog"
      aria-labelledby={titleId}
      onCancel={(e) => {
        e.preventDefault();
        onCancel();
      }}
    >
      <form
        className="dialog-body"
        onSubmit={(e) => {
          e.preventDefault();
          if (value.trim()) onConfirm(value.trim());
        }}
      >
        <h1 id={titleId} className="dialog-title">
          {deviceName} の MAC アドレスを入力
        </h1>
        <p className="muted" style={{ margin: 0, fontSize: 13, lineHeight: 1.55 }}>
          GAN Gen4 の暗号通信にはキューブ固有の <strong>Bluetooth MAC アドレス</strong>（<code className="mono">AA:BB:CC:DD:EE:FF</code>）が必要です。
          <br />
          <strong>macOS の注意:</strong> <code className="mono">chrome://bluetooth-internals</code> は macOS では仮アドレスになるため、以下から確認してください：
          <br />
          ① ネイティブ版 <strong>GAN Cube Studio.app</strong>（またはスマホの <strong>Cube Station</strong>）のデバイス設定に表示される MAC アドレス
          <br />
          ② Chrome で <code className="mono">chrome://flags/#enable-experimental-web-platform-features</code> を <strong>Enabled</strong> にして再起動すると自動取得できます
        </p>
        <input
          className="input mono"
          placeholder="AA:BB:CC:DD:EE:FF"
          value={value}
          onChange={(e) => setValue(e.target.value)}
          autoFocus
        />
        <div className="row-between">
          <button type="button" className="btn" onClick={onCancel}>
            キャンセル
          </button>
          <button type="submit" className="btn btn-primary">
            保存して接続
          </button>
        </div>
      </form>
    </dialog>
  );
}
