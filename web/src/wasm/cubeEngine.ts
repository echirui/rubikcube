import initWasm, {
  analyze_cfop_wasm,
  apply_moves,
  detect_live_cfop_wasm,
  extract_mac_from_manufacturer_data,
  generate_scramble,
  is_solved,
  list_algorithms_wasm,
  map_gan_move_to_view,
  map_gan_state_to_view,
  map_view_move_to_gan,
  plan_cfop_guide_wasm,
  simplify_moves,
  solved_facelets,
  WasmGanSession,
  white_bottom_progress_wasm,
} from './pkg/cube_wasm';

export type FaceSymbol = 'U' | 'R' | 'F' | 'D' | 'L' | 'B';
export type CfopStage = 'Cross' | 'F2L' | 'OLL' | 'PLL';

export interface AlgorithmInfo {
  id: string;
  name: string;
  category: 'PLL' | 'OLL' | 'F2L';
  group: string;
  notation: string;
  tip: string;
  moves: string[];
  setupMoves: string[];
  caseFacelets: string;
}

export interface CfopStageResult {
  stage: CfopStage;
  durationMs: number;
  moveCount: number;
  moves: string[];
  completedAtMs: number;
  tps: number;
}

export interface CfopAnalysis {
  crossFace: FaceSymbol;
  stages: CfopStageResult[];
  totalDurationMs: number;
  totalMoves: number;
  totalTps: number;
  f2lPairsSolved: number;
}

export interface LiveCfopStatus {
  stage: CfopStage;
  crossFace: FaceSymbol;
  f2lPairs: number;
}

export interface CfopGuideStep {
  id: string;
  stage: CfopStage;
  title: string;
  subtitle: string;
  caseName?: string | null;
  yRotation: number;
  rotationPrompt?: string | null;
  userMoves: string[];
  ganMoves: string[];
}

export interface CfopGuidePlan {
  isSolved: boolean;
  activeStage: CfopStage;
  f2lSolvedSlots: number;
  currentStep?: CfopGuideStep | null;
  allRemainingSteps: CfopGuideStep[];
}

export interface WhiteBottomProgress {
  isSolved: boolean;
  activeStage: CfopStage;
  f2lSolvedSlots: number;
}

export interface TimestampedMove {
  moveStr: string;
  timestampMs: number;
}

let wasmReadyPromise: Promise<void> | null = null;

export function ensureCubeWasm(): Promise<void> {
  if (!wasmReadyPromise) {
    wasmReadyPromise = initWasm().then(() => undefined);
  }
  return wasmReadyPromise;
}

export {
  WasmGanSession,
  solved_facelets,
  is_solved,
  apply_moves,
  simplify_moves,
  generate_scramble,
  map_gan_move_to_view,
  map_view_move_to_gan,
  map_gan_state_to_view,
  extract_mac_from_manufacturer_data,
};

export function planCfopGuide(ganFacelets: string, currentYRot = 0): CfopGuidePlan {
  return plan_cfop_guide_wasm(ganFacelets, currentYRot) as CfopGuidePlan;
}

export function checkWhiteBottomProgress(ganFacelets: string): WhiteBottomProgress {
  return white_bottom_progress_wasm(ganFacelets) as WhiteBottomProgress;
}

export function detectLiveCfop(facelets: string, preferredCross?: string): LiveCfopStatus {
  return detect_live_cfop_wasm(facelets, preferredCross) as LiveCfopStatus;
}

export function analyzeCfop(
  initialFacelets: string,
  moves: TimestampedMove[],
  totalDurationMs: number,
): CfopAnalysis {
  return analyze_cfop_wasm(initialFacelets, moves, totalDurationMs) as CfopAnalysis;
}

export function listAlgorithms(): AlgorithmInfo[] {
  return list_algorithms_wasm() as AlgorithmInfo[];
}

// MARK: - Move Helpers & Interactive Scramble Tracker

export function invertMove(m: string): string {
  const f = m[0];
  const suf = m.slice(1);
  if (suf === "'") return f;
  if (suf === '2') return `${f}2`;
  return `${f}'`;
}

export interface ScrambleTrackerState {
  targetMoves: string[];
  targetFacelets: string;
  currentIndex: number;
  halfTurnCompleted: string | null;
  divergenceStack: string[];
}

export function createTracker(targetMoves: string[], startFacelets: string): ScrambleTrackerState {
  const targetFacelets = apply_moves(startFacelets, targetMoves.join(' '));
  return {
    targetMoves: [...targetMoves],
    targetFacelets,
    currentIndex: 0,
    halfTurnCompleted: null,
    divergenceStack: [],
  };
}

export function isTrackerCompleted(t: ScrambleTrackerState): boolean {
  return t.currentIndex >= t.targetMoves.length && t.divergenceStack.length === 0 && t.halfTurnCompleted === null;
}

export function getRecoveryMoves(t: ScrambleTrackerState): string[] {
  if (t.divergenceStack.length === 0) return [];
  const inv = [...t.divergenceStack].reverse().map(invertMove);
  return simplify_moves(inv.join(' '));
}

export function getNextExpectedMove(t: ScrambleTrackerState): string | null {
  const rec = getRecoveryMoves(t);
  if (rec.length > 0) return rec[0];
  if (t.halfTurnCompleted) return t.halfTurnCompleted;
  if (t.currentIndex < t.targetMoves.length) return t.targetMoves[t.currentIndex];
  return null;
}

export function advanceTracker(
  prev: ScrambleTrackerState,
  move: string,
  currentFacelets?: string,
): ScrambleTrackerState {
  if (currentFacelets && currentFacelets === prev.targetFacelets) {
    return {
      ...prev,
      currentIndex: prev.targetMoves.length,
      halfTurnCompleted: null,
      divergenceStack: [],
    };
  }

  if (prev.divergenceStack.length > 0) {
    const nextDiv = simplify_moves([...prev.divergenceStack, move].join(' '));
    return { ...prev, divergenceStack: nextDiv };
  }

  if (prev.currentIndex >= prev.targetMoves.length) {
    return { ...prev, divergenceStack: [move] };
  }

  const expected = prev.targetMoves[prev.currentIndex];
  const expectedFace = expected[0];
  const expectedIsDouble = expected.endsWith('2');

  if (prev.halfTurnCompleted) {
    if (move[0] === expectedFace) {
      if (move === prev.halfTurnCompleted) {
        return {
          ...prev,
          halfTurnCompleted: null,
          currentIndex: prev.currentIndex + 1,
        };
      }
      if (move === invertMove(prev.halfTurnCompleted)) {
        return { ...prev, halfTurnCompleted: null };
      }
    }
    const nextDiv = simplify_moves([prev.halfTurnCompleted, move].join(' '));
    return { ...prev, halfTurnCompleted: null, divergenceStack: nextDiv };
  }

  if (move === expected) {
    return { ...prev, currentIndex: prev.currentIndex + 1 };
  }
  if (expectedIsDouble && move[0] === expectedFace && !move.endsWith('2')) {
    return { ...prev, halfTurnCompleted: move };
  }
  return { ...prev, divergenceStack: [move] };
}

// MARK: - Orientation / Color Helpers (White-Bottom + y-rotations)

const Y_CYCLE: FaceSymbol[] = ['F', 'L', 'B', 'R'];

function mapFaceZ2(f: FaceSymbol): FaceSymbol {
  switch (f) {
    case 'U': return 'D';
    case 'D': return 'U';
    case 'R': return 'L';
    case 'L': return 'R';
    case 'F': return 'F';
    case 'B': return 'B';
  }
}

export function physicalGanFaceForView(viewFace: FaceSymbol, yRot: number): FaceSymbol {
  const k = ((yRot % 4) + 4) % 4;
  let baseFace = viewFace;
  if (k !== 0 && viewFace !== 'U' && viewFace !== 'D') {
    const idx = Y_CYCLE.indexOf(viewFace);
    baseFace = Y_CYCLE[(idx - k + 4) % 4];
  }
  return mapFaceZ2(baseFace);
}

export const GAN_FACE_COLOR_HEX: Record<FaceSymbol, string> = {
  U: '#f7f8fc', // White
  D: '#ffd714', // Yellow
  F: '#0ab856', // Green
  B: '#1565f0', // Blue
  R: '#e3262e', // Red
  L: '#ff730d', // Orange
};

export const GAN_FACE_JP_COLOR: Record<FaceSymbol, string> = {
  U: '白',
  D: '黄',
  F: '緑',
  B: '青',
  R: '赤',
  L: '橙',
};

export function frontColorName(yRot: number): string {
  return GAN_FACE_JP_COLOR[physicalGanFaceForView('F', yRot)];
}

export function japaneseViewFaceHint(viewFace: FaceSymbol, yRot: number): string {
  const pos: Record<FaceSymbol, string> = {
    U: '上',
    D: '下',
    F: '前',
    B: '奥',
    R: '右',
    L: '左',
  };
  const col = GAN_FACE_JP_COLOR[physicalGanFaceForView(viewFace, yRot)];
  return `${pos[viewFace]}(${col})`;
}

export function moveJapaneseInstruction(move: string, yRot: number): string {
  const face = move[0] as FaceSymbol;
  const suf = move.slice(1);
  const label = japaneseViewFaceHint(face, yRot);
  const dir = suf === "'" ? '反時計回り（90°）' : suf === '2' ? '180°（2回まわす）' : '時計回り（90°）';
  return `${label} を ${dir}`;
}

export const STAGE_COLORS: Record<CfopStage, string> = {
  Cross: '#33a6ff',
  F2L: '#2ecc80',
  OLL: '#ffb829',
  PLL: '#e0578f',
};
