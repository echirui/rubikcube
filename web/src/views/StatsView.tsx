import { useId, useMemo, useRef, useState } from 'react';
import {
  Bar,
  BarChart,
  CartesianGrid,
  Cell,
  Line,
  LineChart,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';
import { Download, Trash2 } from 'lucide-react';
import { CfopBreakdownCard } from '../components/SharedWidgets';
import { STAGE_COLORS, type CfopStage } from '../wasm/cubeEngine';
import {
  averageOf,
  bestSingle,
  exportSolvesCsv,
  formatTime,
  formatTimePrecise,
  meanDuration,
  meanStageMs,
  meanTps,
  type SolveRecord,
} from '../store/storage';

interface StatsViewProps {
  solves: SolveRecord[];
  onDeleteSolve: (id: string) => void;
  onClearAll: () => void;
}

const STAGES: CfopStage[] = ['Cross', 'F2L', 'OLL', 'PLL'];

export function StatsView({ solves, onDeleteSolve, onClearAll }: StatsViewProps) {
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const confirmDialogRef = useRef<HTMLDialogElement | null>(null);
  const confirmTitleId = useId();

  const selectedSolve = useMemo(() => {
    if (selectedId) return solves.find((s) => s.id === selectedId) ?? solves[0] ?? null;
    return solves[0] ?? null;
  }, [solves, selectedId]);

  const trendData = useMemo(() => {
    const chrono = [...solves].reverse();
    return chrono.map((s, idx) => {
      let ao5: number | undefined;
      if (idx >= 4) {
        const slice = chrono.slice(idx - 4, idx + 1).reverse();
        const avg = averageOf(5, slice);
        if (avg !== null) ao5 = Number((avg / 1000).toFixed(2));
      }
      return {
        num: idx + 1,
        single: Number((s.durationMs / 1000).toFixed(2)),
        ao5,
      };
    });
  }, [solves]);

  const stageAvgData = useMemo(() => {
    const raw = STAGES.map((st) => ({
      stage: st,
      sec: Number((meanStageMs(st, solves) / 1000).toFixed(2)),
    }));
    const sum = Math.max(0.001, raw.reduce((a, r) => a + r.sec, 0));
    return raw.map((r) => ({ ...r, pct: Math.round((r.sec / sum) * 100) }));
  }, [solves]);

  const best = bestSingle(solves);
  const ao5 = averageOf(5, solves);
  const ao12 = averageOf(12, solves);
  const mean = meanDuration(solves);

  return (
    <div className="page-stack">
      <div className="row-between">
        <h2 style={{ margin: 0, fontSize: 20 }}>統計 & 履歴</h2>
        <div className="row">
          <button
            type="button"
            className="btn"
            disabled={solves.length === 0}
            onClick={() => exportSolvesCsv(solves)}
          >
            <Download size={14} /> CSVエクスポート
          </button>
          <button
            type="button"
            className="btn btn-danger"
            disabled={solves.length === 0}
            onClick={() => confirmDialogRef.current?.showModal()}
          >
            <Trash2 size={14} /> 履歴クリア
          </button>
        </div>
      </div>

      {/* KPI Grid */}
      <div className="kpi-grid">
        <div className="kpi-card">
          <span className="muted" style={{ fontSize: 12 }}>ソルブ回数</span>
          <strong className="mono" style={{ fontSize: 24, color: '#3b82f6' }}>{solves.length}</strong>
        </div>
        <div className="kpi-card">
          <span className="muted" style={{ fontSize: 12 }}>自己ベスト</span>
          <strong className="mono" style={{ fontSize: 24, color: '#f59e0b' }}>
            {best !== null ? formatTimePrecise(best) : '—'}
          </strong>
        </div>
        <div className="kpi-card">
          <span className="muted" style={{ fontSize: 12 }}>現在 Ao5</span>
          <strong className="mono" style={{ fontSize: 24, color: '#22c55e' }}>
            {ao5 !== null ? formatTime(ao5) : '—'}
          </strong>
        </div>
        <div className="kpi-card">
          <span className="muted" style={{ fontSize: 12 }}>現在 Ao12</span>
          <strong className="mono" style={{ fontSize: 24, color: '#a855f7' }}>
            {ao12 !== null ? formatTime(ao12) : '—'}
          </strong>
        </div>
        <div className="kpi-card">
          <span className="muted" style={{ fontSize: 12 }}>平均タイム</span>
          <strong className="mono" style={{ fontSize: 24, color: '#06b6d4' }}>
            {mean !== null ? formatTime(mean) : '—'}
          </strong>
        </div>
        <div className="kpi-card">
          <span className="muted" style={{ fontSize: 12 }}>平均 TPS</span>
          <strong className="mono" style={{ fontSize: 24, color: '#ec4899' }}>
            {solves.length > 0 ? meanTps(solves).toFixed(2) : '—'}
          </strong>
        </div>
      </div>

      {solves.length === 0 ? (
        <section className="card" style={{ textAlign: 'center', paddingBlock: 42 }}>
          <h3 style={{ margin: '0 0 8px' }}>ソルブ記録がまだありません</h3>
          <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>
            タイマータブで GAN i4 Maglev（または仮想キューブ）を使ってソルブを完了すると、タイム推移グラフや CFOP 分析が表示されます。
          </p>
        </section>
      ) : (
        <>
          <div className="split-2">
            <section className="card">
              <div className="row-between" style={{ marginBlockEnd: 10 }}>
                <strong>タイム推移（単発 & Ao5）</strong>
                <div className="row" style={{ fontSize: 12 }}>
                  <span style={{ color: '#3b82f6' }}>● Single</span>
                  <span style={{ color: '#f97316' }}>― Ao5</span>
                </div>
              </div>
              <div style={{ inlineSize: '100%', blockSize: 230 }}>
                <ResponsiveContainer width="100%" height="100%">
                  <LineChart data={trendData}>
                    <CartesianGrid strokeDasharray="3 3" stroke="rgba(148,163,184,0.18)" />
                    <XAxis dataKey="num" stroke="#94a3b8" fontSize={12} />
                    <YAxis stroke="#94a3b8" fontSize={12} unit="s" />
                    <Tooltip
                      contentStyle={{
                        background: '#161b24',
                        border: '1px solid rgba(255,255,255,0.12)',
                        borderRadius: 8,
                        color: '#f1f5f9',
                      }}
                    />
                    <Line type="monotone" dataKey="single" name="Single (s)" stroke="#3b82f6" strokeWidth={2} dot={{ r: 3 }} />
                    <Line type="monotone" dataKey="ao5" name="Ao5 (s)" stroke="#f97316" strokeWidth={2.5} dot={false} />
                  </LineChart>
                </ResponsiveContainer>
              </div>
            </section>

            <section className="card">
              <strong style={{ display: 'block', marginBlockEnd: 10 }}>CFOP 平均配分</strong>
              <div style={{ inlineSize: '100%', blockSize: 230 }}>
                <ResponsiveContainer width="100%" height="100%">
                  <BarChart data={stageAvgData} layout="vertical" margin={{ left: 6, right: 16 }}>
                    <CartesianGrid strokeDasharray="3 3" stroke="rgba(148,163,184,0.15)" />
                    <XAxis type="number" stroke="#94a3b8" fontSize={12} unit="s" />
                    <YAxis type="category" dataKey="stage" stroke="#94a3b8" fontSize={12} width={44} />
                    <Tooltip
                      formatter={(val: number, _name, item) => [`${val}s (${item.payload.pct}%)`, '平均']}
                      contentStyle={{
                        background: '#161b24',
                        border: '1px solid rgba(255,255,255,0.12)',
                        borderRadius: 8,
                        color: '#f1f5f9',
                      }}
                    />
                    <Bar dataKey="sec" radius={[0, 6, 6, 0]}>
                      {stageAvgData.map((entry) => (
                        <Cell key={entry.stage} fill={STAGE_COLORS[entry.stage]} />
                      ))}
                    </Bar>
                  </BarChart>
                </ResponsiveContainer>
              </div>
            </section>
          </div>

          {selectedSolve && (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
              <div className="row-between">
                <div className="row">
                  <strong>選択中のソルブ詳細</strong>
                  <span className="muted" style={{ fontSize: 12 }}>
                    {new Date(selectedSolve.dateIso).toLocaleString()}
                  </span>
                </div>
                <span className="mono muted" style={{ fontSize: 12 }}>
                  スクランブル: {selectedSolve.scramble.join(' ')}
                </span>
              </div>
              <CfopBreakdownCard solve={selectedSolve} isPb={selectedSolve.durationMs === best} />
            </div>
          )}

          <section className="card" style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
            <strong>ソルブ履歴一覧（クリックで CFOP 詳細を表示）</strong>
            {solves.map((s, idx) => {
              const num = solves.length - idx;
              const isSel = selectedSolve?.id === s.id;
              return (
                <div
                  key={s.id}
                  onClick={() => setSelectedId(s.id)}
                  className="row-between"
                  style={{
                    padding: '8px 12px',
                    borderRadius: 9,
                    background: isSel
                      ? 'color-mix(in srgb, var(--accent) 16%, transparent)'
                      : 'var(--bg-elevated)',
                    cursor: 'pointer',
                  }}
                >
                  <div className="row" style={{ gap: 12 }}>
                    <span className="mono muted" style={{ inlineSize: 34, fontSize: 12 }}>#{num}</span>
                    <strong className="mono" style={{ inlineSize: 78, fontSize: 15 }}>
                      {formatTimePrecise(s.durationMs)}s
                    </strong>
                    <div className="row" style={{ gap: 5 }}>
                      {s.cfop.stages.map((st) => (
                        <span
                          key={st.stage}
                          className="mono"
                          style={{
                            fontSize: 11,
                            padding: '2px 6px',
                            borderRadius: 5,
                            background: `color-mix(in srgb, ${STAGE_COLORS[st.stage]} 18%, transparent)`,
                            color: STAGE_COLORS[st.stage],
                          }}
                        >
                          {st.stage} {(st.durationMs / 1000).toFixed(1)}
                        </span>
                      ))}
                    </div>
                  </div>
                  <div className="row" style={{ gap: 10 }}>
                    <span className="muted" style={{ fontSize: 12 }}>{s.cfop.totalMoves}手</span>
                    <span className="mono" style={{ fontSize: 12, color: '#22c55e' }}>
                      {s.cfop.totalTps.toFixed(2)} TPS
                    </span>
                    <button
                      type="button"
                      className="btn btn-sm"
                      onClick={(e) => {
                        e.stopPropagation();
                        onDeleteSolve(s.id);
                      }}
                      aria-label="この記録を削除"
                    >
                      <Trash2 size={12} />
                    </button>
                  </div>
                </div>
              );
            })}
          </section>
        </>
      )}

      {/* Native <dialog> confirmation (Modern Web Guidance compliant) */}
      <dialog ref={confirmDialogRef} className="app-dialog" aria-labelledby={confirmTitleId}>
        <form
          method="dialog"
          className="dialog-body"
          onSubmit={(e) => {
            const submitter = (e.nativeEvent as SubmitEvent).submitter as HTMLButtonElement | null;
            if (submitter?.value === 'delete') {
              onClearAll();
              setSelectedId(null);
            }
          }}
        >
          <h1 id={confirmTitleId} className="dialog-title">
            すべてのソルブ履歴を削除しますか？
          </h1>
          <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>
            この操作は元に戻せません。必要であれば先に CSV エクスポートを行ってください。
          </p>
          <div className="row-between">
            <button type="submit" value="cancel" className="btn" autoFocus>
              キャンセル
            </button>
            <button type="submit" value="delete" className="btn btn-danger">
              すべて削除
            </button>
          </div>
        </form>
      </dialog>
    </div>
  );
}
