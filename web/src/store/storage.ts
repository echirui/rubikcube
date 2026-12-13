import type { CfopAnalysis, CfopStage, TimestampedMove } from '../wasm/cubeEngine';

export interface SolveRecord {
  id: string;
  dateIso: string;
  durationMs: number;
  scramble: string[];
  moves: TimestampedMove[];
  cfop: CfopAnalysis;
  deviceName: string;
}

export interface DrillAttempt {
  id: string;
  algorithmId: string;
  dateIso: string;
  durationMs: number;
  moveCount: number;
  mistakes: number;
}

const SOLVES_KEY = 'gan_cube_studio_solves_v1';
const DRILLS_KEY = 'gan_cube_studio_drills_v1';

export function loadSolves(): SolveRecord[] {
  try {
    return JSON.parse(localStorage.getItem(SOLVES_KEY) || '[]');
  } catch {
    return [];
  }
}

export function saveSolves(solves: SolveRecord[]) {
  localStorage.setItem(SOLVES_KEY, JSON.stringify(solves));
}

export function loadDrills(): DrillAttempt[] {
  try {
    return JSON.parse(localStorage.getItem(DRILLS_KEY) || '[]');
  } catch {
    return [];
  }
}

export function saveDrills(drills: DrillAttempt[]) {
  localStorage.setItem(DRILLS_KEY, JSON.stringify(drills));
}

export function formatTime(ms: number): string {
  const sec = Math.max(0, ms) / 1000;
  if (sec >= 60) {
    const mins = Math.floor(sec / 60);
    const rem = sec - mins * 60;
    return `${mins}:${rem.toFixed(2).padStart(5, '0')}`;
  }
  return sec.toFixed(2);
}

export function formatTimePrecise(ms: number): string {
  const sec = Math.max(0, ms) / 1000;
  if (sec >= 60) {
    const mins = Math.floor(sec / 60);
    const rem = sec - mins * 60;
    return `${mins}:${rem.toFixed(3).padStart(6, '0')}`;
  }
  return sec.toFixed(3);
}

export function averageOf(n: number, solves: SolveRecord[]): number | null {
  if (solves.length < n || n < 3) return null;
  const window = solves
    .slice(0, n)
    .map((s) => s.durationMs)
    .sort((a, b) => a - b);
  const trimmed = window.slice(1, -1);
  if (trimmed.length === 0) return null;
  return Math.round(trimmed.reduce((a, b) => a + b, 0) / trimmed.length);
}

export function bestSingle(solves: SolveRecord[]): number | null {
  if (solves.length === 0) return null;
  return Math.min(...solves.map((s) => s.durationMs));
}

export function meanDuration(solves: SolveRecord[]): number | null {
  if (solves.length === 0) return null;
  return Math.round(solves.reduce((a, s) => a + s.durationMs, 0) / solves.length);
}

export function meanTps(solves: SolveRecord[]): number {
  if (solves.length === 0) return 0;
  return solves.reduce((a, s) => a + s.cfop.totalTps, 0) / solves.length;
}

export function meanStageMs(stage: CfopStage, solves: SolveRecord[]): number {
  const vals = solves
    .map((s) => s.cfop.stages.find((st) => st.stage === stage)?.durationMs)
    .filter((v): v is number => v !== undefined);
  if (vals.length === 0) return 0;
  return vals.reduce((a, b) => a + b, 0) / vals.length;
}

export function exportSolvesCsv(solves: SolveRecord[]) {
  const rows = ['Date,Time(s),Moves,TPS,Cross(s),F2L(s),OLL(s),PLL(s),CrossFace,Scramble,Device'];
  for (const s of solves) {
    const getSt = (st: CfopStage) => ((s.cfop.stages.find((x) => x.stage === st)?.durationMs ?? 0) / 1000).toFixed(3);
    rows.push(
      `${s.dateIso},${(s.durationMs / 1000).toFixed(3)},${s.cfop.totalMoves},${s.cfop.totalTps.toFixed(2)},${getSt('Cross')},${getSt('F2L')},${getSt('OLL')},${getSt('PLL')},${s.cfop.crossFace},"${s.scramble.join(' ')}","${s.deviceName}"`,
    );
  }
  const blob = new Blob([rows.join('\n')], { type: 'text/csv;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = 'gan_cube_solves.csv';
  a.click();
  URL.revokeObjectURL(url);
}
