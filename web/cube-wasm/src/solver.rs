use crate::algorithms::{OLL_ALGS, PLL_ALGS};
use crate::cube::{
    CubeMove, CubeState, Face, TurnAmount, WhiteBottomMapper, CORNER_FACELET_MAP, EDGE_FACELET_MAP,
};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::OnceLock;

// MARK: - CFOP Stage & Analysis Models

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CfopStageResult {
    pub stage: String, // "Cross" | "F2L" | "OLL" | "PLL"
    pub duration_ms: i64,
    pub move_count: usize,
    pub moves: Vec<String>,
    pub completed_at_ms: i64,
    pub tps: f64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CfopAnalysis {
    pub cross_face: String,
    pub stages: Vec<CfopStageResult>,
    pub total_duration_ms: i64,
    pub total_moves: usize,
    pub total_tps: f64,
    pub f2l_pairs_solved: usize,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LiveCfopStatus {
    pub stage: String,
    pub cross_face: String,
    pub f2l_pairs: usize,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimestampedMoveInput {
    pub move_str: String,
    pub timestamp_ms: i64,
}

// MARK: - Guide Mode Models

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CfopGuideStep {
    pub id: String,
    pub stage: String,
    pub title: String,
    pub subtitle: String,
    pub case_name: Option<String>,
    pub y_rotation: i32,
    pub rotation_prompt: Option<String>,
    pub user_moves: Vec<String>,
    pub gan_moves: Vec<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CfopGuidePlan {
    pub is_solved: bool,
    pub active_stage: String,
    pub f2l_solved_slots: usize,
    pub current_step: Option<CfopGuideStep>,
    pub all_remaining_steps: Vec<CfopGuideStep>,
}

/// Ultra-fast O(1) progress snapshot for White-Bottom Guide Mode (zero BFS overhead per move).
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WhiteBottomProgress {
    pub is_solved: bool,
    pub active_stage: String,
    pub f2l_solved_slots: usize,
}

pub fn check_white_bottom_progress(gan_state: &CubeState) -> WhiteBottomProgress {
    if gan_state.is_solved() {
        return WhiteBottomProgress {
            is_solved: true,
            active_stage: "PLL".to_string(),
            f2l_solved_slots: 4,
        };
    }
    let view = WhiteBottomMapper::gan_to_view_state(gan_state, 0);
    if !is_cross_solved(&view, Face::D) {
        return WhiteBottomProgress {
            is_solved: false,
            active_stage: "Cross".to_string(),
            f2l_solved_slots: 0,
        };
    }
    let f2l_slots = F2L_SLOTS.iter().filter(|s| is_f2l_slot_solved(s, &view)).count();
    if f2l_slots < 4 {
        return WhiteBottomProgress {
            is_solved: false,
            active_stage: "F2L".to_string(),
            f2l_solved_slots: f2l_slots,
        };
    }
    if !is_u_oriented(&view) {
        return WhiteBottomProgress {
            is_solved: false,
            active_stage: "OLL".to_string(),
            f2l_solved_slots: 4,
        };
    }
    WhiteBottomProgress {
        is_solved: false,
        active_stage: "PLL".to_string(),
        f2l_solved_slots: 4,
    }
}

// MARK: - Edge & Corner Inspection Helpers

const EDGE_COLORS: [(Face, Face); 12] = [
    (Face::U, Face::R),
    (Face::U, Face::F),
    (Face::U, Face::L),
    (Face::U, Face::B),
    (Face::D, Face::R),
    (Face::D, Face::F),
    (Face::D, Face::L),
    (Face::D, Face::B),
    (Face::F, Face::R),
    (Face::F, Face::L),
    (Face::B, Face::L),
    (Face::B, Face::R),
];

const CORNER_COLORS: [(Face, Face, Face); 8] = [
    (Face::U, Face::R, Face::F),
    (Face::U, Face::F, Face::L),
    (Face::U, Face::L, Face::B),
    (Face::U, Face::B, Face::R),
    (Face::D, Face::F, Face::R),
    (Face::D, Face::L, Face::F),
    (Face::D, Face::B, Face::L),
    (Face::D, Face::R, Face::B),
];

fn is_edge_solved(state: &CubeState, edge_idx: usize) -> bool {
    let [a, b] = EDGE_FACELET_MAP[edge_idx];
    let (ca, cb) = EDGE_COLORS[edge_idx];
    state.facelets[a] == ca && state.facelets[b] == cb
}

fn is_corner_solved(state: &CubeState, corner_idx: usize) -> bool {
    let [a, b, c] = CORNER_FACELET_MAP[corner_idx];
    let (ca, cb, cc) = CORNER_COLORS[corner_idx];
    state.facelets[a] == ca && state.facelets[b] == cb && state.facelets[c] == cc
}

pub fn is_cross_solved(state: &CubeState, cross_face: Face) -> bool {
    let mut solved = 0;
    for i in 0..12 {
        let (a, b) = EDGE_COLORS[i];
        if (a == cross_face || b == cross_face) && is_edge_solved(state, i) {
            solved += 1;
        }
    }
    solved == 4
}

pub fn solved_f2l_pairs_count(state: &CubeState, cross_face: Face) -> usize {
    if !is_cross_solved(state, cross_face) {
        return 0;
    }
    let opp = cross_face.opposite();
    let mut count = 0;
    for ci in 0..8 {
        let (c0, c1, c2) = CORNER_COLORS[ci];
        if c0 != cross_face && c1 != cross_face && c2 != cross_face {
            continue;
        }
        let sides: Vec<Face> = [c0, c1, c2]
            .into_iter()
            .filter(|&f| f != cross_face)
            .collect();
        for ei in 0..12 {
            let (e0, e1) = EDGE_COLORS[ei];
            if e0 == cross_face || e1 == cross_face || e0 == opp || e1 == opp {
                continue;
            }
            if (e0 == sides[0] && e1 == sides[1]) || (e0 == sides[1] && e1 == sides[0]) {
                if is_corner_solved(state, ci) && is_edge_solved(state, ei) {
                    count += 1;
                }
                break;
            }
        }
    }
    count
}

pub fn is_f2l_solved(state: &CubeState, cross_face: Face) -> bool {
    solved_f2l_pairs_count(state, cross_face) == 4
}

pub fn is_oll_solved(state: &CubeState, cross_face: Face) -> bool {
    if !is_f2l_solved(state, cross_face) {
        return false;
    }
    let ll = cross_face.opposite();
    let offset = (ll as usize) * 9;
    (0..9).all(|i| state.facelets[offset + i] == ll)
}

pub fn detect_live_cfop(state: &CubeState, preferred: Option<Face>) -> LiveCfopStatus {
    if state.is_solved() {
        return LiveCfopStatus {
            stage: "PLL".to_string(),
            cross_face: preferred.unwrap_or(Face::U).to_char().to_string(),
            f2l_pairs: 4,
        };
    }
    let mut order = Vec::with_capacity(6);
    if let Some(p) = preferred {
        order.push(p);
    }
    for f in [Face::U, Face::D, Face::F, Face::R, Face::L, Face::B] {
        if !order.contains(&f) {
            order.push(f);
        }
    }

    for &f in &order {
        if is_oll_solved(state, f) {
            return LiveCfopStatus {
                stage: "PLL".to_string(),
                cross_face: f.to_char().to_string(),
                f2l_pairs: 4,
            };
        }
    }
    for &f in &order {
        if is_f2l_solved(state, f) {
            return LiveCfopStatus {
                stage: "OLL".to_string(),
                cross_face: f.to_char().to_string(),
                f2l_pairs: 4,
            };
        }
    }
    let mut best: Option<(Face, usize)> = None;
    for &f in &order {
        if is_cross_solved(state, f) {
            let pairs = solved_f2l_pairs_count(state, f);
            if best.map_or(true, |(_, bp)| pairs > bp) {
                best = Some((f, pairs));
            }
        }
    }
    if let Some((f, pairs)) = best {
        return LiveCfopStatus {
            stage: "F2L".to_string(),
            cross_face: f.to_char().to_string(),
            f2l_pairs: pairs,
        };
    }
    LiveCfopStatus {
        stage: "Cross".to_string(),
        cross_face: preferred.unwrap_or(Face::U).to_char().to_string(),
        f2l_pairs: 0,
    }
}

pub fn analyze_cfop(
    initial_state: &CubeState,
    moves_in: &[TimestampedMoveInput],
    total_duration_ms: i64,
) -> CfopAnalysis {
    let parsed: Vec<(CubeMove, i64)> = moves_in
        .iter()
        .filter_map(|m| CubeMove::parse(&m.move_str).map(|cm| (cm, m.timestamp_ms)))
        .collect();
    let total_time = total_duration_ms.max(parsed.last().map(|x| x.1).unwrap_or(0));

    if parsed.is_empty() {
        return CfopAnalysis {
            cross_face: "U".to_string(),
            stages: vec![],
            total_duration_ms: total_time,
            total_moves: 0,
            total_tps: 0.0,
            f2l_pairs_solved: 0,
        };
    }

    let mut states = Vec::with_capacity(parsed.len() + 1);
    states.push(*initial_state);
    let mut cur = *initial_state;
    for &(mv, _) in &parsed {
        cur.apply(mv);
        states.push(cur);
    }

    let priority = [Face::U, Face::D, Face::F, Face::R, Face::L, Face::B];
    let mut chosen = Face::U;
    let mut best_f2l = usize::MAX;
    for &f in &priority {
        if let Some(idx) = states.iter().position(|s| is_f2l_solved(s, f)) {
            if idx < best_f2l {
                best_f2l = idx;
                chosen = f;
            }
        }
    }
    if best_f2l == usize::MAX {
        let mut best_cross = usize::MAX;
        for &f in &priority {
            if let Some(idx) = states.iter().position(|s| is_cross_solved(s, f)) {
                if idx < best_cross {
                    best_cross = idx;
                    chosen = f;
                }
            }
        }
    }

    let cross_idx = states
        .iter()
        .position(|s| is_cross_solved(s, chosen))
        .unwrap_or(parsed.len());
    let f2l_idx = states[cross_idx..]
        .iter()
        .position(|s| is_f2l_solved(s, chosen))
        .map(|off| cross_idx + off)
        .unwrap_or(parsed.len());
    let oll_idx = states[f2l_idx..]
        .iter()
        .position(|s| is_oll_solved(s, chosen))
        .map(|off| f2l_idx + off)
        .unwrap_or(parsed.len());
    let pll_idx = parsed.len();

    let time_at = |state_idx: usize| -> i64 {
        if state_idx == 0 {
            0
        } else if state_idx >= parsed.len() {
            total_time
        } else {
            parsed[state_idx - 1].1
        }
    };
    let slice_moves = |from: usize, to: usize| -> Vec<CubeMove> {
        if to <= from {
            return vec![];
        }
        let raw: Vec<CubeMove> = parsed[from..to].iter().map(|x| x.0).collect();
        CubeMove::simplify(&raw)
    };

    let t_cross = time_at(cross_idx);
    let t_f2l = time_at(f2l_idx);
    let t_oll = time_at(oll_idx);
    let t_pll = total_time;

    let make_stage = |name: &str, dur: i64, moves: Vec<CubeMove>, comp: i64| -> CfopStageResult {
        let d = dur.max(0);
        let tps = if d > 0 {
            moves.len() as f64 / (d as f64 / 1000.0)
        } else {
            0.0
        };
        CfopStageResult {
            stage: name.to_string(),
            duration_ms: d,
            move_count: moves.len(),
            moves: moves.iter().map(|m| m.notation()).collect(),
            completed_at_ms: comp,
            tps,
        }
    };

    let s_cross = make_stage("Cross", t_cross, slice_moves(0, cross_idx), t_cross);
    let s_f2l = make_stage("F2L", t_f2l - t_cross, slice_moves(cross_idx, f2l_idx), t_f2l);
    let s_oll = make_stage("OLL", t_oll - t_f2l, slice_moves(f2l_idx, oll_idx), t_oll);
    let s_pll = make_stage("PLL", t_pll - t_oll, slice_moves(oll_idx, pll_idx), t_pll);

    let total_moves = s_cross.move_count + s_f2l.move_count + s_oll.move_count + s_pll.move_count;
    let total_tps = if total_time > 0 {
        total_moves as f64 / (total_time as f64 / 1000.0)
    } else {
        0.0
    };
    let pairs = solved_f2l_pairs_count(states.last().unwrap(), chosen);

    CfopAnalysis {
        cross_face: chosen.to_char().to_string(),
        stages: vec![s_cross, s_f2l, s_oll, s_pll],
        total_duration_ms: total_time,
        total_moves,
        total_tps,
        f2l_pairs_solved: pairs,
    }
}

// MARK: - White-Bottom Real-Time CFOP Guide Solver (B-free F2L + y/y'/y2 + 57 1-Look OLL + 21 PLL)

fn all_18_moves() -> [CubeMove; 18] {
    let mut arr = [CubeMove::new(Face::U, TurnAmount::Cw); 18];
    let mut k = 0;
    for f in Face::ALL {
        for a in [TurnAmount::Cw, TurnAmount::Ccw, TurnAmount::Double] {
            arr[k] = CubeMove::new(f, a);
            k += 1;
        }
    }
    arr
}

fn inverse_move_idx(idx: usize) -> usize {
    let face = idx / 3;
    let amt = match idx % 3 {
        0 => 1,
        1 => 0,
        _ => 2,
    };
    face * 3 + amt
}

fn locate_edge(state: &CubeState, primary: Face, secondary: Face) -> usize {
    for (idx, &[a, b]) in EDGE_FACELET_MAP.iter().enumerate() {
        let ca = state.facelets[a];
        let cb = state.facelets[b];
        if ca == primary && cb == secondary {
            return idx * 2;
        }
        if ca == secondary && cb == primary {
            return idx * 2 + 1;
        }
    }
    0
}

fn locate_corner(state: &CubeState, primary: Face, side_a: Face, side_b: Face) -> usize {
    for (idx, &[a, b, c]) in CORNER_FACELET_MAP.iter().enumerate() {
        let fa = state.facelets[a];
        let fb = state.facelets[b];
        let fc = state.facelets[c];
        if fa == primary && ((fb == side_a && fc == side_b) || (fb == side_b && fc == side_a)) {
            return idx * 3;
        }
        if fb == primary && ((fa == side_a && fc == side_b) || (fa == side_b && fc == side_a)) {
            return idx * 3 + 1;
        }
        if fc == primary && ((fa == side_a && fb == side_b) || (fa == side_b && fb == side_a)) {
            return idx * 3 + 2;
        }
    }
    0
}

fn encode_cross(state: &CubeState) -> u32 {
    let e_dr = locate_edge(state, Face::D, Face::R) as u32;
    let e_df = locate_edge(state, Face::D, Face::F) as u32;
    let e_dl = locate_edge(state, Face::D, Face::L) as u32;
    let e_db = locate_edge(state, Face::D, Face::B) as u32;
    e_dr | (e_df << 5) | (e_dl << 10) | (e_db << 15)
}

const SOLVED_CROSS_CODE: u32 = (4 * 2) | ((5 * 2) << 5) | ((6 * 2) << 10) | ((7 * 2) << 15);

struct CrossTables {
    moves: [CubeMove; 18],
    edge_table: [[u32; 24]; 18],
    backward: HashMap<u32, Vec<u8>>,
}

static CROSS_TABLES: OnceLock<CrossTables> = OnceLock::new();

fn cross_tables() -> &'static CrossTables {
    CROSS_TABLES.get_or_init(|| {
        let moves = all_18_moves();
        let solved = CubeState::solved();
        let mut edge_table = [[0u32; 24]; 18];

        for (mi, &mv) in moves.iter().enumerate() {
            let after = solved.applying(mv);
            for orig_pos in 0..12 {
                let [oa, ob] = EDGE_FACELET_MAP[orig_pos];
                let p = solved.facelets[oa];
                let s = solved.facelets[ob];
                let new0 = locate_edge(&after, p, s) as u32;
                edge_table[mi][orig_pos * 2] = new0;
                edge_table[mi][orig_pos * 2 + 1] = new0 ^ 1;
            }
        }

        let step = |code: u32, mi: usize| -> u32 {
            let m = &edge_table[mi];
            let e0 = m[(code & 0x1F) as usize];
            let e1 = m[((code >> 5) & 0x1F) as usize];
            let e2 = m[((code >> 10) & 0x1F) as usize];
            let e3 = m[((code >> 15) & 0x1F) as usize];
            e0 | (e1 << 5) | (e2 << 10) | (e3 << 15)
        };

        let mut backward: HashMap<u32, Vec<u8>> = HashMap::with_capacity(42_000);
        backward.insert(SOLVED_CROSS_CODE, vec![]);
        let mut frontier: Vec<(u32, Vec<u8>)> = vec![(SOLVED_CROSS_CODE, vec![])];

        for _ in 0..4 {
            let mut next = Vec::new();
            for (code, path) in &frontier {
                let last_face = path.first().map(|&idx| moves[idx as usize].face);
                for mi in 0..18 {
                    if Some(moves[mi].face) == last_face {
                        continue;
                    }
                    let inv = inverse_move_idx(mi);
                    let prev_code = step(*code, inv);
                    if !backward.contains_key(&prev_code) {
                        let mut new_path = Vec::with_capacity(path.len() + 1);
                        new_path.push(mi as u8);
                        new_path.extend_from_slice(path);
                        backward.insert(prev_code, new_path.clone());
                        next.push((prev_code, new_path));
                    }
                }
            }
            frontier = next;
        }

        CrossTables {
            moves,
            edge_table,
            backward,
        }
    })
}

fn step_cross_code(tables: &CrossTables, code: u32, mi: usize) -> u32 {
    let m = &tables.edge_table[mi];
    let e0 = m[(code & 0x1F) as usize];
    let e1 = m[((code >> 5) & 0x1F) as usize];
    let e2 = m[((code >> 10) & 0x1F) as usize];
    let e3 = m[((code >> 15) & 0x1F) as usize];
    e0 | (e1 << 5) | (e2 << 10) | (e3 << 15)
}

fn solve_white_cross(state: &CubeState) -> Vec<CubeMove> {
    let tables = cross_tables();
    let start_code = encode_cross(state);
    if start_code == SOLVED_CROSS_CODE {
        return vec![];
    }
    if let Some(tail) = tables.backward.get(&start_code) {
        return tail.iter().map(|&i| tables.moves[i as usize]).collect();
    }

    let mut visited: HashSet<u32> = HashSet::with_capacity(30_000);
    visited.insert(start_code);
    let mut frontier: Vec<(u32, Vec<u8>)> = vec![(start_code, vec![])];

    for _ in 0..4 {
        let mut next = Vec::new();
        for (code, path) in &frontier {
            let last_face = path.last().map(|&idx| tables.moves[idx as usize].face);
            for mi in 0..18 {
                if Some(tables.moves[mi].face) == last_face {
                    continue;
                }
                let next_code = step_cross_code(tables, *code, mi);
                if let Some(tail) = tables.backward.get(&next_code) {
                    let mut full: Vec<CubeMove> = path
                        .iter()
                        .map(|&i| tables.moves[i as usize])
                        .collect();
                    full.push(tables.moves[mi]);
                    for &t in tail {
                        full.push(tables.moves[t as usize]);
                    }
                    return CubeMove::simplify(&full);
                }
                if visited.insert(next_code) {
                    let mut np = path.clone();
                    np.push(mi as u8);
                    next.push((next_code, np));
                }
            }
        }
        frontier = next;
    }

    // Fallback: solve DR+DF first, then remaining
    let sub = solve_cross_two_edges(tables, start_code);
    let mid = state.applying_seq(&sub);
    let mut acc = sub;
    if encode_cross(&mid) != SOLVED_CROSS_CODE {
        acc.extend(solve_white_cross(&mid));
    }
    CubeMove::simplify(&acc)
}

fn solve_cross_two_edges(tables: &CrossTables, start: u32) -> Vec<CubeMove> {
    let goal = (4 * 2) | ((5 * 2) << 5);
    let mask = |c: u32| c & 0x3FF;
    if mask(start) == goal {
        return vec![];
    }
    let mut visited: HashSet<u32> = HashSet::new();
    visited.insert(mask(start));
    let mut q: VecDeque<(u32, Vec<u8>)> = VecDeque::new();
    q.push_back((start, vec![]));

    while let Some((code, path)) = q.pop_front() {
        if path.len() >= 5 {
            continue;
        }
        let last_face = path.last().map(|&i| tables.moves[i as usize].face);
        for mi in 0..18 {
            if Some(tables.moves[mi].face) == last_face {
                continue;
            }
            let next = step_cross_code(tables, code, mi);
            let m = mask(next);
            if m == goal {
                let mut res: Vec<CubeMove> = path.iter().map(|&i| tables.moves[i as usize]).collect();
                res.push(tables.moves[mi]);
                return res;
            }
            if visited.insert(m) {
                let mut np = path.clone();
                np.push(mi as u8);
                q.push_back((next, np));
            }
        }
    }
    vec![]
}

// MARK: - B-Free F2L Slot Solver

struct F2LSlotSpec {
    side_a: Face,
    side_b: Face,
    corner_pos: usize,
    edge_pos: usize,
    triggers: &'static [&'static str],
    extract: &'static str,
}

const F2L_SLOTS: [F2LSlotSpec; 4] = [
    F2LSlotSpec {
        side_a: Face::F,
        side_b: Face::R,
        corner_pos: 4,
        edge_pos: 8,
        triggers: &["R U R'", "R U' R'", "R U2 R'", "F' U' F", "F' U F", "F' U2 F"],
        extract: "R U R'",
    },
    F2LSlotSpec {
        side_a: Face::F,
        side_b: Face::L,
        corner_pos: 5,
        edge_pos: 9,
        triggers: &["L' U' L", "L' U L", "L' U2 L", "F U F'", "F U' F'", "F U2 F'"],
        extract: "L' U' L",
    },
    F2LSlotSpec {
        side_a: Face::B,
        side_b: Face::R,
        corner_pos: 7,
        edge_pos: 11,
        triggers: &["R' U' R", "R' U R", "R' U2 R"],
        extract: "R' U' R",
    },
    F2LSlotSpec {
        side_a: Face::B,
        side_b: Face::L,
        corner_pos: 6,
        edge_pos: 10,
        triggers: &["L U L'", "L U' L'", "L U2 L'"],
        extract: "L U L'",
    },
];

fn is_f2l_slot_solved(slot: &F2LSlotSpec, state: &CubeState) -> bool {
    locate_corner(state, Face::D, slot.side_a, slot.side_b) == slot.corner_pos * 3
        && locate_edge(state, slot.side_a, slot.side_b) == slot.edge_pos * 2
}

fn solve_single_f2l_slot(
    slot: &F2LSlotSpec,
    unsolved_indices: &[usize],
    slot_idx: usize,
    state: &CubeState,
) -> Vec<CubeMove> {
    let pair_key = |s: &CubeState| -> usize {
        let c = locate_corner(s, Face::D, slot.side_a, slot.side_b);
        let e = locate_edge(s, slot.side_a, slot.side_b);
        c * 24 + e
    };

    let goal = (slot.corner_pos * 3) * 24 + (slot.edge_pos * 2);
    let start_key = pair_key(state);
    if start_key == goal {
        return vec![];
    }

    let mut actions: Vec<Vec<CubeMove>> = vec![
        vec![CubeMove::new(Face::U, TurnAmount::Cw)],
        vec![CubeMove::new(Face::U, TurnAmount::Ccw)],
        vec![CubeMove::new(Face::U, TurnAmount::Double)],
    ];
    for &t in slot.triggers {
        actions.push(CubeMove::parse_seq(t));
    }
    for &other_i in unsolved_indices {
        if other_i != slot_idx {
            actions.push(CubeMove::parse_seq(F2L_SLOTS[other_i].extract));
        }
    }

    let mut visited = [false; 576];
    visited[start_key] = true;
    let mut q: VecDeque<(CubeState, Vec<CubeMove>)> = VecDeque::new();
    q.push_back((*state, vec![]));

    while let Some((cur, moves)) = q.pop_front() {
        if moves.len() > 24 {
            continue;
        }
        for act in &actions {
            if act.len() == 1 && act[0].face == Face::U {
                if let Some(last) = moves.last() {
                    if last.face == Face::U {
                        continue;
                    }
                }
            }
            let next_state = cur.applying_seq(act);
            let key = pair_key(&next_state);
            let mut combined = moves.clone();
            combined.extend_from_slice(act);
            let simp = CubeMove::simplify(&combined);
            if key == goal {
                return simp;
            }
            if !visited[key] {
                visited[key] = true;
                q.push_back((next_state, simp));
            }
        }
    }
    vec![]
}

fn f2l_slot_label(slot: &F2LSlotSpec, y_rot: i32) -> String {
    let pos = match (slot.side_a, slot.side_b) {
        (Face::F, Face::R) => "手前右",
        (Face::F, Face::L) => "手前左",
        (Face::B, Face::R) => "奥右",
        _ => "奥左",
    };
    let c1 = WhiteBottomMapper::physical_gan_face(slot.side_a, y_rot).japanese_gan_color();
    let c2 = WhiteBottomMapper::physical_gan_face(slot.side_b, y_rot).japanese_gan_color();
    format!("{} ({}・{})", pos, c1, c2)
}

fn is_u_oriented(state: &CubeState) -> bool {
    (0..9).all(|i| state.facelets[i] == Face::U)
}

fn auf_options() -> [Vec<CubeMove>; 4] {
    [
        vec![],
        vec![CubeMove::new(Face::U, TurnAmount::Cw)],
        vec![CubeMove::new(Face::U, TurnAmount::Ccw)],
        vec![CubeMove::new(Face::U, TurnAmount::Double)],
    ]
}

fn make_step(
    id: String,
    stage: &str,
    title: String,
    subtitle: String,
    case_name: Option<String>,
    y_rot: i32,
    rotation_prompt: Option<String>,
    moves: &[CubeMove],
) -> CfopGuideStep {
    let y = y_rot.rem_euclid(4);
    let user_moves = moves.iter().map(|m| m.notation()).collect();
    let gan_moves = moves
        .iter()
        .map(|&m| WhiteBottomMapper::view_to_gan_move(m, y).notation())
        .collect();
    CfopGuideStep {
        id,
        stage: stage.to_string(),
        title,
        subtitle,
        case_name,
        y_rotation: y,
        rotation_prompt,
        user_moves,
        gan_moves,
    }
}

fn solve_oll_step(state: &CubeState, y_rot: i32) -> Option<CfopGuideStep> {
    if is_u_oriented(state) {
        return None;
    }
    let aufs = auf_options();
    for alg in OLL_ALGS {
        let alg_moves = CubeMove::parse_seq(alg.notation);
        for auf in &aufs {
            let candidate = state.applying_seq(auf).applying_seq(&alg_moves);
            if is_u_oriented(&candidate) {
                let mut combined = auf.clone();
                combined.extend_from_slice(&alg_moves);
                let simp = CubeMove::simplify(&combined);
                let auf_hint = if auf.is_empty() {
                    String::new()
                } else {
                    format!("（最初に {} で向き調整）", CubeMove::format_seq(auf))
                };
                return Some(make_step(
                    format!("oll-{}", alg.id),
                    "OLL",
                    "OLL（上面の黄色を揃える）".to_string(),
                    format!("{}{}", alg.tip, auf_hint),
                    Some(alg.name.to_string()),
                    y_rot,
                    None,
                    &simp,
                ));
            }
        }
    }
    None
}

fn solve_pll_step(state: &CubeState, y_rot: i32) -> Option<CfopGuideStep> {
    if state.is_solved() {
        return None;
    }
    let aufs = auf_options();
    for auf in &aufs[1..] {
        if state.applying_seq(auf).is_solved() {
            return Some(make_step(
                "pll-auf".to_string(),
                "PLL",
                "最終調整（AUF）".to_string(),
                "PLLスキップ！上面を合わせて完成です。".to_string(),
                Some("AUF".to_string()),
                y_rot,
                None,
                auf,
            ));
        }
    }
    for alg in PLL_ALGS {
        let alg_moves = CubeMove::parse_seq(alg.notation);
        for pre in &aufs {
            let after = state.applying_seq(pre).applying_seq(&alg_moves);
            for post in &aufs {
                if after.applying_seq(post).is_solved() {
                    let mut combined = pre.clone();
                    combined.extend_from_slice(&alg_moves);
                    combined.extend_from_slice(post);
                    let simp = CubeMove::simplify(&combined);
                    let pre_txt = if pre.is_empty() {
                        String::new()
                    } else {
                        format!("先頭 {} で向き合わせ → ", CubeMove::format_seq(pre))
                    };
                    let post_txt = if post.is_empty() {
                        String::new()
                    } else {
                        format!(" → 最後に {} で完成", CubeMove::format_seq(post))
                    };
                    return Some(make_step(
                        format!("pll-{}", alg.id),
                        "PLL",
                        "PLL（最終層を完成させる）".to_string(),
                        format!("{}{}{}", pre_txt, alg.tip, post_txt),
                        Some(alg.name.to_string()),
                        y_rot,
                        None,
                        &simp,
                    ));
                }
            }
        }
    }
    None
}

fn count_solved_cross_edges(state: &CubeState) -> usize {
    let mut c = 0;
    if locate_edge(state, Face::D, Face::R) == 4 * 2 { c += 1; }
    if locate_edge(state, Face::D, Face::F) == 5 * 2 { c += 1; }
    if locate_edge(state, Face::D, Face::L) == 6 * 2 { c += 1; }
    if locate_edge(state, Face::D, Face::B) == 7 * 2 { c += 1; }
    c
}

pub fn plan_cfop_guide(gan_state: &CubeState, current_y_rot: i32) -> CfopGuidePlan {
    let base_wb = WhiteBottomMapper::map_state_z2(gan_state);
    let start_y = current_y_rot.rem_euclid(4);

    if base_wb.is_solved() {
        return CfopGuidePlan {
            is_solved: true,
            active_stage: "PLL".to_string(),
            f2l_solved_slots: 4,
            current_step: None,
            all_remaining_steps: vec![],
        };
    }

    let mut active_y = start_y;
    let mut sim = WhiteBottomMapper::rotate_state_y(&base_wb, active_y);
    let mut steps: Vec<CfopGuideStep> = Vec::new();

    // 1. White Cross (D face)
    let cross_solved_initially = encode_cross(&sim) == SOLVED_CROSS_CODE;
    if !cross_solved_initially {
        let cross_moves = solve_white_cross(&sim);
        if !cross_moves.is_empty() {
            let solved_edges = count_solved_cross_edges(&sim);
            steps.push(make_step(
                "step-cross".to_string(),
                "Cross",
                "白クロス（下面）".to_string(),
                format!(
                    "白センターの周りに4つの白エッジを揃えます（現在 {}/4 エッジ完成）。",
                    solved_edges
                ),
                Some(format!("White Cross ({}手)", cross_moves.len())),
                active_y,
                None,
                &cross_moves,
            ));
            sim = sim.applying_seq(&cross_moves);
        }
    }

    // 2. F2L (4 slots: front-first, zero B moves, y/y'/y2 rotations for back slots)
    let initial_view = WhiteBottomMapper::rotate_state_y(&base_wb, start_y);
    let initial_solved_slots = F2L_SLOTS
        .iter()
        .filter(|s| is_f2l_slot_solved(s, &initial_view))
        .count();
    let mut step_order = F2L_SLOTS
        .iter()
        .filter(|s| is_f2l_slot_solved(s, &sim))
        .count();

    loop {
        let cur_unsolved: Vec<usize> = (0..4)
            .filter(|&i| !is_f2l_slot_solved(&F2L_SLOTS[i], &sim))
            .collect();
        if cur_unsolved.is_empty() {
            break;
        }
        let front_unsolved: Vec<usize> = cur_unsolved
            .iter()
            .copied()
            .filter(|&i| F2L_SLOTS[i].side_a == Face::F)
            .collect();

        let candidate_deltas: &[i32] = if front_unsolved.is_empty() {
            &[2, 1, 3]
        } else {
            &[0]
        };

        let mut best_target_y = active_y;
        let mut best_slot_idx = cur_unsolved[0];
        let mut best_moves: Vec<CubeMove> = Vec::new();
        let mut best_score = i32::MAX;
        let mut best_view_state = sim;

        for &delta in candidate_deltas {
            let target_y = (active_y + delta).rem_euclid(4);
            let rot_state = WhiteBottomMapper::rotate_state_y(&sim, delta);
            let rot_unsolved: Vec<usize> = (0..4)
                .filter(|&i| !is_f2l_slot_solved(&F2L_SLOTS[i], &rot_state))
                .collect();
            let rot_front: Vec<usize> = rot_unsolved
                .iter()
                .copied()
                .filter(|&i| F2L_SLOTS[i].side_a == Face::F)
                .collect();
            if rot_front.is_empty() {
                continue;
            }
            for &si in &rot_front {
                let slot = &F2L_SLOTS[si];
                let candidate = solve_single_f2l_slot(slot, &rot_unsolved, si, &rot_state);
                if candidate.is_empty() {
                    continue;
                }
                let c_pos = locate_corner(&rot_state, Face::D, slot.side_a, slot.side_b) / 3;
                let e_pos = locate_edge(&rot_state, slot.side_a, slot.side_b) / 2;
                let visible_u = (if c_pos < 4 { 1 } else { 0 }) + (if e_pos < 4 { 1 } else { 0 });
                let f_pen = candidate.iter().filter(|m| m.face == Face::F).count() as i32;
                let left_bias = if slot.side_b == Face::L { 1 } else { 0 };
                let both_front_bonus = if rot_front.len() >= 2 && rot_unsolved.len() == 2 {
                    -3
                } else {
                    0
                };
                let score = candidate.len() as i32 + f_pen - visible_u * 2 + left_bias + both_front_bonus;

                if best_moves.is_empty() || score < best_score {
                    best_target_y = target_y;
                    best_slot_idx = si;
                    best_moves = candidate;
                    best_score = score;
                    best_view_state = rot_state;
                }
            }
        }

        if best_moves.is_empty() {
            break;
        }

        let rot_prompt = WhiteBottomMapper::rotation_description(active_y, best_target_y);
        let rot_tag = WhiteBottomMapper::rotation_notation(active_y, best_target_y);
        active_y = best_target_y;
        sim = best_view_state;
        step_order = (step_order + 1).min(4);

        let slot = &F2L_SLOTS[best_slot_idx];
        let label = f2l_slot_label(slot, active_y);
        let c_pos = locate_corner(&sim, Face::D, slot.side_a, slot.side_b) / 3;
        let e_pos = locate_edge(&sim, slot.side_a, slot.side_b) / 2;
        let vis_hint = if c_pos < 4 && e_pos < 4 {
            "（対象パーツ2つとも上面に見えています）"
        } else if c_pos < 4 || e_pos < 4 {
            "（対象パーツが上面に見えています）"
        } else {
            ""
        };
        let rot_prefix = rot_prompt
            .as_ref()
            .map(|p| format!("まず {} → ", p))
            .unwrap_or_default();

        let phys_a = WhiteBottomMapper::physical_gan_face(slot.side_a, active_y);
        let phys_b = WhiteBottomMapper::physical_gan_face(slot.side_b, active_y);
        let case_name = match rot_tag {
            Some(tag) => format!("{} 持ち替え + {}", tag, label),
            None => format!("Slot {}: {}", step_order, label),
        };

        steps.push(make_step(
            format!("f2l-{}{}-{}", phys_a.to_char(), phys_b.to_char(), step_order),
            "F2L",
            format!("F2L {}/4 — {}", step_order, label),
            format!(
                "{}下面の白クロスを崩さずに {} のペアを揃えます{}。",
                rot_prefix, label, vis_hint
            ),
            Some(case_name),
            active_y,
            rot_prompt,
            &best_moves,
        ));
        sim = sim.applying_seq(&best_moves);
        step_order = F2L_SLOTS
            .iter()
            .filter(|s| is_f2l_slot_solved(s, &sim))
            .count();
    }

    // 3. 1-Look OLL (1 step!)
    if !is_u_oriented(&sim) {
        if let Some(oll_step) = solve_oll_step(&sim, active_y) {
            let parsed = CubeMove::parse_seq(&oll_step.user_moves.join(" "));
            sim = sim.applying_seq(&parsed);
            steps.push(oll_step);
        }
    }

    // 4. 21-PLL + AUF
    if !sim.is_solved() {
        if let Some(pll_step) = solve_pll_step(&sim, active_y) {
            steps.push(pll_step);
        }
    }

    let active_stage = steps
        .first()
        .map(|s| s.stage.clone())
        .unwrap_or_else(|| "PLL".to_string());
    let current_step = steps.first().cloned();

    CfopGuidePlan {
        is_solved: false,
        active_stage,
        f2l_solved_slots: if cross_solved_initially {
            initial_solved_slots
        } else {
            0
        },
        current_step,
        all_remaining_steps: steps,
    }
}
