mod algorithms;
mod cube;
mod gan_crypto;
mod solver;

use algorithms::build_all_algorithms;
use cube::{CubeMove, CubeState, Face, TurnAmount, WhiteBottomMapper};
use gan_crypto::{extract_mac_from_mfg, DecodeResult, GanDecodedEvent, GanProtocolSession};
use solver::{
    analyze_cfop, check_white_bottom_progress, detect_live_cfop, plan_cfop_guide,
    TimestampedMoveInput,
};
use wasm_bindgen::prelude::*;

fn random_u32() -> u32 {
    let mut buf = [0u8; 4];
    let _ = getrandom::getrandom(&mut buf);
    u32::from_le_bytes(buf)
}

#[wasm_bindgen]
pub fn solved_facelets() -> String {
    CubeState::solved().to_kociemba()
}

#[wasm_bindgen]
pub fn is_solved(facelets: &str) -> bool {
    CubeState::from_kociemba(facelets)
        .map(|s| s.is_solved())
        .unwrap_or(false)
}

#[wasm_bindgen]
pub fn apply_moves(facelets: &str, moves_str: &str) -> String {
    let mut state = CubeState::from_kociemba(facelets).unwrap_or_else(CubeState::solved);
    for mv in CubeMove::parse_seq(moves_str) {
        state.apply(mv);
    }
    state.to_kociemba()
}

#[wasm_bindgen]
pub fn simplify_moves(moves_str: &str) -> Vec<String> {
    let parsed = CubeMove::parse_seq(moves_str);
    CubeMove::simplify(&parsed)
        .into_iter()
        .map(|m| m.notation())
        .collect()
}

#[wasm_bindgen]
pub fn generate_scramble(length: usize) -> Vec<String> {
    let mut moves: Vec<CubeMove> = Vec::with_capacity(length);
    let amounts = [TurnAmount::Cw, TurnAmount::Ccw, TurnAmount::Double];

    while moves.len() < length {
        let candidate = Face::ALL[(random_u32() as usize) % 6];
        if let Some(&last) = moves.last() {
            if candidate == last.face {
                continue;
            }
            if moves.len() >= 2 {
                let prev2 = moves[moves.len() - 2];
                if candidate.axis() == last.face.axis() && candidate == prev2.face {
                    continue;
                }
            }
        }
        let amt = amounts[(random_u32() as usize) % 3];
        moves.push(CubeMove::new(candidate, amt));
    }
    moves.into_iter().map(|m| m.notation()).collect()
}

#[wasm_bindgen]
pub fn map_gan_move_to_view(move_str: &str, y_rot: i32) -> String {
    CubeMove::parse(move_str)
        .map(|m| WhiteBottomMapper::gan_to_view_move(m, y_rot).notation())
        .unwrap_or_else(|| move_str.to_string())
}

#[wasm_bindgen]
pub fn map_view_move_to_gan(move_str: &str, y_rot: i32) -> String {
    CubeMove::parse(move_str)
        .map(|m| WhiteBottomMapper::view_to_gan_move(m, y_rot).notation())
        .unwrap_or_else(|| move_str.to_string())
}

#[wasm_bindgen]
pub fn map_gan_state_to_view(gan_facelets: &str, y_rot: i32) -> String {
    let state = CubeState::from_kociemba(gan_facelets).unwrap_or_else(CubeState::solved);
    WhiteBottomMapper::gan_to_view_state(&state, y_rot).to_kociemba()
}

#[wasm_bindgen]
pub fn plan_cfop_guide_wasm(gan_facelets: &str, current_y_rot: i32) -> Result<JsValue, JsValue> {
    let state = CubeState::from_kociemba(gan_facelets).unwrap_or_else(CubeState::solved);
    let plan = plan_cfop_guide(&state, current_y_rot);
    serde_wasm_bindgen::to_value(&plan).map_err(|e| JsValue::from_str(&e.to_string()))
}

#[wasm_bindgen]
pub fn white_bottom_progress_wasm(gan_facelets: &str) -> Result<JsValue, JsValue> {
    let state = CubeState::from_kociemba(gan_facelets).unwrap_or_else(CubeState::solved);
    let prog = check_white_bottom_progress(&state);
    serde_wasm_bindgen::to_value(&prog).map_err(|e| JsValue::from_str(&e.to_string()))
}

#[wasm_bindgen]
pub fn detect_live_cfop_wasm(facelets: &str, preferred_cross: Option<String>) -> Result<JsValue, JsValue> {
    let state = CubeState::from_kociemba(facelets).unwrap_or_else(CubeState::solved);
    let pref = preferred_cross
        .and_then(|s| s.chars().next())
        .and_then(Face::from_char);
    let status = detect_live_cfop(&state, pref);
    serde_wasm_bindgen::to_value(&status).map_err(|e| JsValue::from_str(&e.to_string()))
}

#[wasm_bindgen]
pub fn analyze_cfop_wasm(
    initial_facelets: &str,
    moves_js: JsValue,
    total_duration_ms: f64,
) -> Result<JsValue, JsValue> {
    let initial = CubeState::from_kociemba(initial_facelets).unwrap_or_else(CubeState::solved);
    let moves: Vec<TimestampedMoveInput> = serde_wasm_bindgen::from_value(moves_js)
        .map_err(|e| JsValue::from_str(&e.to_string()))?;
    let analysis = analyze_cfop(&initial, &moves, total_duration_ms.round() as i64);
    serde_wasm_bindgen::to_value(&analysis).map_err(|e| JsValue::from_str(&e.to_string()))
}

#[wasm_bindgen]
pub fn list_algorithms_wasm() -> Result<JsValue, JsValue> {
    let algs = build_all_algorithms();
    serde_wasm_bindgen::to_value(&algs).map_err(|e| JsValue::from_str(&e.to_string()))
}

#[wasm_bindgen]
pub fn extract_mac_from_manufacturer_data(bytes: &[u8], has_cic_prefix: bool) -> Option<String> {
    extract_mac_from_mfg(bytes, has_cic_prefix)
}

#[wasm_bindgen]
pub struct WasmGanSession {
    inner: GanProtocolSession,
    last_gyro: [f64; 4],
    pending_result: Option<DecodeResult>,
}

#[wasm_bindgen]
impl WasmGanSession {
    #[wasm_bindgen(constructor)]
    pub fn new(mac: &str, generation: &str, is_moyu: bool) -> Result<WasmGanSession, JsValue> {
        let inner = GanProtocolSession::new(mac, generation, is_moyu)
            .map_err(|e| JsValue::from_str(&e))?;
        Ok(Self {
            inner,
            last_gyro: [0.0, 0.0, 0.0, 1.0],
            pending_result: None,
        })
    }

    pub fn encrypt_command(&mut self, command: &str) -> Result<Vec<u8>, JsValue> {
        self.inner
            .create_encrypted_command(command)
            .map_err(|e| JsValue::from_str(&e))
    }

    /// Zero-allocation fast path for 60Hz BLE notifications:
    /// - returns 0: unrecognized / ignored packet (0 JS allocations)
    /// - returns 1: pure GYRO packet stored in `gyro_x/y/z/w()` (0 JS allocations!)
    /// - returns 2: non-gyro event(s) or outbound commands ready via `take_decoded_result()`
    pub fn decode_packet_fast(&mut self, encrypted: &[u8], timestamp_ms: f64) -> Result<u8, JsValue> {
        let res = self
            .inner
            .decode_packet(encrypted, timestamp_ms.round() as i64)
            .map_err(|e| JsValue::from_str(&e))?;

        if res.outbound_commands.is_empty() && res.events.is_empty() {
            return Ok(0);
        }
        if res.outbound_commands.is_empty() && res.events.len() == 1 {
            if let GanDecodedEvent::Gyro { x, y, z, w, .. } = res.events[0] {
                self.last_gyro = [x, y, z, w];
                return Ok(1);
            }
        }
        self.pending_result = Some(res);
        Ok(2)
    }

    pub fn gyro_x(&self) -> f64 {
        self.last_gyro[0]
    }

    pub fn gyro_y(&self) -> f64 {
        self.last_gyro[1]
    }

    pub fn gyro_z(&self) -> f64 {
        self.last_gyro[2]
    }

    pub fn gyro_w(&self) -> f64 {
        self.last_gyro[3]
    }

    pub fn take_decoded_result(&mut self) -> Result<JsValue, JsValue> {
        match self.pending_result.take() {
            Some(res) => serde_wasm_bindgen::to_value(&res)
                .map_err(|e| JsValue::from_str(&e.to_string())),
            None => Ok(JsValue::NULL),
        }
    }

    pub fn decode_packet(&mut self, encrypted: &[u8], timestamp_ms: f64) -> Result<JsValue, JsValue> {
        let res = self
            .inner
            .decode_packet(encrypted, timestamp_ms.round() as i64)
            .map_err(|e| JsValue::from_str(&e))?;
        serde_wasm_bindgen::to_value(&res).map_err(|e| JsValue::from_str(&e.to_string()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::algorithms::{OLL_ALGS, PLL_ALGS};
    use crate::cube::to_kociemba_facelets;
    use crate::gan_crypto::{GanDecodedEvent, GanEncrypter};
    use crate::solver::{is_f2l_solved, is_oll_solved};
    use std::collections::HashSet;

    #[test]
    fn test_fr_reference_vector() {
        let mut s = CubeState::solved();
        s.apply(CubeMove::new(Face::F, TurnAmount::Cw));
        s.apply(CubeMove::new(Face::R, TurnAmount::Cw));
        assert_eq!(
            s.to_kociemba(),
            "UUFUUFLLFUUURRRRRRFFRFFDFFDRRBDDBDDBLLDLLDLLDLBBUBBUBB"
        );
        let cp = [0, 5, 2, 1, 7, 4, 6, 3];
        let co = [1, 2, 0, 2, 1, 1, 0, 2];
        let ep = [1, 9, 2, 3, 11, 8, 6, 7, 4, 5, 10, 0];
        let eo = [1, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0];
        assert_eq!(
            to_kociemba_facelets(&cp, &co, &ep, &eo).unwrap(),
            "UUFUUFLLFUUURRRRRRFFRFFDFFDRRBDDBDDBLLDLLDLLDLBBUBBUBB"
        );
    }

    #[test]
    fn test_white_bottom_mapper_y_commutation() {
        let base = CubeState::solved().applying_seq(&CubeMove::parse_seq("R U F' D2 L B' R2 U'"));
        for y_rot in 0..4 {
            for f in Face::ALL {
                for a in [TurnAmount::Cw, TurnAmount::Ccw, TurnAmount::Double] {
                    let gm = CubeMove::new(f, a);
                    let vm = WhiteBottomMapper::gan_to_view_move(gm, y_rot);
                    assert_eq!(WhiteBottomMapper::view_to_gan_move(vm, y_rot), gm);
                    let lhs = WhiteBottomMapper::gan_to_view_state(&base.applying(gm), y_rot);
                    let rhs = WhiteBottomMapper::gan_to_view_state(&base, y_rot).applying(vm);
                    assert_eq!(lhs, rhs);
                }
            }
        }
    }

    #[test]
    fn test_all_57_olls_and_21_plls() {
        assert_eq!(OLL_ALGS.len(), 57);
        assert_eq!(PLL_ALGS.len(), 21);

        let top_indices: Vec<usize> = (0..9)
            .chain([9, 10, 11, 18, 19, 20, 36, 37, 38, 45, 46, 47])
            .collect();
        let mut seen = HashSet::new();
        for alg in OLL_ALGS {
            let moves = CubeMove::parse_seq(alg.notation);
            let st = CubeState::solved().applying_seq(&moves);
            assert!(is_f2l_solved(&st, Face::D), "OLL {} broke F2L", alg.name);

            let mut cur = CubeState::solved().applying_seq(&CubeMove::invert_seq(&moves));
            let mut vars = Vec::new();
            for _ in 0..4 {
                let p: String = top_indices
                    .iter()
                    .map(|&i| if cur.facelets[i] == Face::U { '1' } else { '0' })
                    .collect();
                vars.push(p);
                cur.apply(CubeMove::new(Face::U, TurnAmount::Cw));
            }
            vars.sort();
            assert!(seen.insert(vars[0].clone()), "Duplicate OLL {}", alg.name);
        }
        assert_eq!(seen.len(), 57);

        for alg in PLL_ALGS {
            let moves = CubeMove::parse_seq(alg.notation);
            let st = CubeState::solved().applying_seq(&moves);
            assert!(is_oll_solved(&st, Face::D), "PLL {} broke F2L/OLL", alg.name);
        }
    }

    #[test]
    fn test_100_random_scrambles_bfree_f2l_and_1look_oll() {
        for trial in 0..100 {
            let scramble_strs = generate_scramble(20);
            let scramble: Vec<CubeMove> = scramble_strs
                .iter()
                .filter_map(|s| CubeMove::parse(s))
                .collect();
            let mut gan_state = CubeState::solved().applying_seq(&scramble);
            let plan = plan_cfop_guide(&gan_state, 0);
            assert!(!plan.all_remaining_steps.is_empty());

            let oll_count = plan
                .all_remaining_steps
                .iter()
                .filter(|s| s.stage == "OLL")
                .count();
            assert!(oll_count <= 1, "Trial {} had {} OLL steps", trial, oll_count);

            for step in &plan.all_remaining_steps {
                if step.stage == "F2L" {
                    for mv in &step.user_moves {
                        assert!(!mv.starts_with('B'), "Trial {} F2L used B move: {}", trial, mv);
                    }
                    assert!(step.title.contains("手前"), "Trial {} F2L not front: {}", trial, step.title);
                }
                let gan_moves: Vec<CubeMove> = step
                    .gan_moves
                    .iter()
                    .filter_map(|s| CubeMove::parse(s))
                    .collect();
                gan_state = gan_state.applying_seq(&gan_moves);
            }
            assert!(gan_state.is_solved(), "Trial {} did not solve!", trial);
        }
    }

    #[test]
    fn test_gan_aes_and_gen4_decode() {
        let enc = GanEncrypter::from_mac("AA:BB:CC:DD:EE:FF", false).unwrap();
        let msg = [0xDDu8, 0x04, 0, 0xED, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14];
        let ct = enc.encrypt(&msg).unwrap();
        assert_ne!(ct.as_slice(), &msg);
        assert_eq!(enc.decrypt(&ct).unwrap().as_slice(), &msg);

        let raw_mfg = [0x01u8, 0x02, 0x10, 0x20, 0x30, 0xFF, 0xEE, 0xDD, 0xCC, 0xBB, 0xAA, 0x99];
        assert_eq!(extract_mac_from_mfg(&raw_mfg, true).as_deref(), Some("AA:BB:CC:DD:EE:FF"));
        assert_eq!(extract_mac_from_mfg(&raw_mfg[2..], false).as_deref(), Some("AA:BB:CC:DD:EE:FF"));

        let mut sess = GanProtocolSession::new("AA:BB:CC:DD:EE:FF", "gen4", false).unwrap();
        let mut bat = [0u8; 20];
        bat[0] = 0xEF;
        bat[1] = 2;
        bat[3] = 92;
        let res = sess.decode_decrypted(&bat, 1000);
        assert!(matches!(res.events.first(), Some(GanDecodedEvent::Battery { level: 92, .. })));
    }
}
