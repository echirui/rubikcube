use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum Face {
    U = 0, // White (GAN internal) / Yellow (White-bottom user view)
    R = 1, // Red (GAN) / Orange (White-bottom y=0)
    F = 2, // Green
    D = 3, // Yellow (GAN) / White (White-bottom)
    L = 4, // Orange (GAN) / Red (White-bottom y=0)
    B = 5, // Blue
}

impl Face {
    pub const ALL: [Face; 6] = [Face::U, Face::R, Face::F, Face::D, Face::L, Face::B];

    pub fn from_char(c: char) -> Option<Face> {
        match c {
            'U' | 'u' => Some(Face::U),
            'R' | 'r' => Some(Face::R),
            'F' | 'f' => Some(Face::F),
            'D' | 'd' => Some(Face::D),
            'L' | 'l' => Some(Face::L),
            'B' | 'b' => Some(Face::B),
            _ => None,
        }
    }

    pub fn to_char(self) -> char {
        match self {
            Face::U => 'U',
            Face::R => 'R',
            Face::F => 'F',
            Face::D => 'D',
            Face::L => 'L',
            Face::B => 'B',
        }
    }

    pub fn opposite(self) -> Face {
        match self {
            Face::U => Face::D,
            Face::D => Face::U,
            Face::R => Face::L,
            Face::L => Face::R,
            Face::F => Face::B,
            Face::B => Face::F,
        }
    }

    pub fn axis(self) -> u8 {
        match self {
            Face::U | Face::D => 0,
            Face::R | Face::L => 1,
            Face::F | Face::B => 2,
        }
    }

    pub fn japanese_gan_color(self) -> &'static str {
        match self {
            Face::U => "白",
            Face::R => "赤",
            Face::F => "緑",
            Face::D => "黄",
            Face::L => "橙",
            Face::B => "青",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum TurnAmount {
    Cw = 1,
    Double = 2,
    Ccw = 3,
}

impl TurnAmount {
    pub fn from_mod4(v: u8) -> Option<TurnAmount> {
        match v % 4 {
            1 => Some(TurnAmount::Cw),
            2 => Some(TurnAmount::Double),
            3 => Some(TurnAmount::Ccw),
            _ => None,
        }
    }

    pub fn inverse(self) -> TurnAmount {
        match self {
            TurnAmount::Cw => TurnAmount::Ccw,
            TurnAmount::Ccw => TurnAmount::Cw,
            TurnAmount::Double => TurnAmount::Double,
        }
    }

    pub fn suffix(self) -> &'static str {
        match self {
            TurnAmount::Cw => "",
            TurnAmount::Double => "2",
            TurnAmount::Ccw => "'",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct CubeMove {
    pub face: Face,
    pub amount: TurnAmount,
}

impl CubeMove {
    pub const fn new(face: Face, amount: TurnAmount) -> Self {
        Self { face, amount }
    }

    pub fn parse(s: &str) -> Option<Self> {
        let trimmed = s.trim();
        let mut chars = trimmed.chars();
        let face = Face::from_char(chars.next()?)?;
        let rest: String = chars.collect();
        let amount = match rest.as_str() {
            "" => TurnAmount::Cw,
            "'" | "’" => TurnAmount::Ccw,
            "2" | "2'" => TurnAmount::Double,
            _ => return None,
        };
        Some(Self { face, amount })
    }

    pub fn notation(self) -> String {
        format!("{}{}", self.face.to_char(), self.amount.suffix())
    }

    pub fn inverse(self) -> Self {
        Self {
            face: self.face,
            amount: self.amount.inverse(),
        }
    }

    pub fn parse_seq(text: &str) -> Vec<CubeMove> {
        text.replace(['(', ')'], " ")
            .split_whitespace()
            .filter_map(CubeMove::parse)
            .collect()
    }

    pub fn format_seq(moves: &[CubeMove]) -> String {
        moves
            .iter()
            .map(|m| m.notation())
            .collect::<Vec<_>>()
            .join(" ")
    }

    pub fn invert_seq(moves: &[CubeMove]) -> Vec<CubeMove> {
        moves.iter().rev().map(|m| m.inverse()).collect()
    }

    pub fn simplify(moves: &[CubeMove]) -> Vec<CubeMove> {
        let mut stack: Vec<CubeMove> = Vec::with_capacity(moves.len());
        for &m in moves {
            if let Some(last) = stack.last().copied() {
                if last.face == m.face {
                    stack.pop();
                    let combined = (last.amount as u8 + m.amount as u8) % 4;
                    if let Some(amt) = TurnAmount::from_mod4(combined) {
                        stack.push(CubeMove::new(m.face, amt));
                    }
                    continue;
                }
            }
            stack.push(m);
        }
        stack
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct CubeState {
    pub facelets: [Face; 54],
}

impl CubeState {
    pub fn solved() -> Self {
        let mut facelets = [Face::U; 54];
        for (f_idx, &f) in Face::ALL.iter().enumerate() {
            for i in 0..9 {
                facelets[f_idx * 9 + i] = f;
            }
        }
        Self { facelets }
    }

    pub fn from_kociemba(s: &str) -> Option<Self> {
        if s.len() != 54 {
            return None;
        }
        let mut facelets = [Face::U; 54];
        for (i, ch) in s.chars().enumerate() {
            facelets[i] = Face::from_char(ch)?;
        }
        Some(Self { facelets })
    }

    pub fn to_kociemba(&self) -> String {
        self.facelets.iter().map(|f| f.to_char()).collect()
    }

    pub fn is_solved(&self) -> bool {
        for f_idx in 0..6 {
            let center = self.facelets[f_idx * 9 + 4];
            for i in 0..9 {
                if self.facelets[f_idx * 9 + i] != center {
                    return false;
                }
            }
        }
        true
    }

    pub fn apply(&mut self, m: CubeMove) {
        for _ in 0..(m.amount as u8) {
            self.apply_cw(m.face);
        }
    }

    pub fn applying(&self, m: CubeMove) -> Self {
        let mut copy = *self;
        copy.apply(m);
        copy
    }

    pub fn applying_seq(&self, moves: &[CubeMove]) -> Self {
        let mut copy = *self;
        for &m in moves {
            copy.apply(m);
        }
        copy
    }

    fn cycle(&mut self, a: usize, b: usize, c: usize, d: usize) {
        let tmp = self.facelets[d];
        self.facelets[d] = self.facelets[c];
        self.facelets[c] = self.facelets[b];
        self.facelets[b] = self.facelets[a];
        self.facelets[a] = tmp;
    }

    fn apply_cw(&mut self, face: Face) {
        let o = (face as usize) * 9;
        self.cycle(o + 0, o + 2, o + 8, o + 6);
        self.cycle(o + 1, o + 5, o + 7, o + 3);
        match face {
            Face::U => {
                self.cycle(18, 36, 45, 9);
                self.cycle(19, 37, 46, 10);
                self.cycle(20, 38, 47, 11);
            }
            Face::R => {
                self.cycle(20, 2, 51, 29);
                self.cycle(23, 5, 48, 32);
                self.cycle(26, 8, 45, 35);
            }
            Face::F => {
                self.cycle(6, 9, 29, 44);
                self.cycle(7, 12, 28, 41);
                self.cycle(8, 15, 27, 38);
            }
            Face::D => {
                self.cycle(24, 15, 51, 42);
                self.cycle(25, 16, 52, 43);
                self.cycle(26, 17, 53, 44);
            }
            Face::L => {
                self.cycle(0, 18, 27, 53);
                self.cycle(3, 21, 30, 50);
                self.cycle(6, 24, 33, 47);
            }
            Face::B => {
                self.cycle(2, 36, 33, 17);
                self.cycle(1, 39, 34, 14);
                self.cycle(0, 42, 35, 11);
            }
        }
    }
}

// MARK: - Kociemba Facelets Conversion from CP/CO/EP/EO (matches gan-web-bluetooth)

pub const CORNER_FACELET_MAP: [[usize; 3]; 8] = [
    [8, 9, 20],   // URF
    [6, 18, 38],  // UFL
    [0, 36, 47],  // ULB
    [2, 45, 11],  // UBR
    [29, 26, 15], // DFR
    [27, 44, 24], // DLF
    [33, 53, 42], // DBL
    [35, 17, 51], // DRB
];

pub const EDGE_FACELET_MAP: [[usize; 2]; 12] = [
    [5, 10],  // UR
    [7, 19],  // UF
    [3, 37],  // UL
    [1, 46],  // UB
    [32, 16], // DR
    [28, 25], // DF
    [30, 43], // DL
    [34, 52], // DB
    [23, 12], // FR
    [21, 41], // FL
    [50, 39], // BL
    [48, 14], // BR
];

pub fn to_kociemba_facelets(cp: &[usize; 8], co: &[usize; 8], ep: &[usize; 12], eo: &[usize; 12]) -> Option<String> {
    let mut cp_mask = 0u16;
    for &v in cp {
        if v >= 8 {
            return None;
        }
        cp_mask |= 1 << v;
    }
    if cp_mask != 0xFF {
        return None;
    }
    let mut ep_mask = 0u16;
    for &v in ep {
        if v >= 12 {
            return None;
        }
        ep_mask |= 1 << v;
    }
    if ep_mask != 0xFFF {
        return None;
    }
    if co.iter().any(|&v| v >= 3) || eo.iter().any(|&v| v >= 2) {
        return None;
    }
    let mut facelets = [Face::U; 54];
    for i in 0..54 {
        facelets[i] = Face::ALL[i / 9];
    }
    for i in 0..8 {
        for p in 0..3 {
            let target = CORNER_FACELET_MAP[i][(p + co[i]) % 3];
            let src_face = CORNER_FACELET_MAP[cp[i]][p] / 9;
            facelets[target] = Face::ALL[src_face];
        }
    }
    for i in 0..12 {
        for p in 0..2 {
            let target = EDGE_FACELET_MAP[i][(p + eo[i]) % 2];
            let src_face = EDGE_FACELET_MAP[ep[i]][p] / 9;
            facelets[target] = Face::ALL[src_face];
        }
    }
    Some(CubeState { facelets }.to_kociemba())
}

// MARK: - White-Bottom Mapper (z2 flip + y-axis rotations 0..3)

pub struct WhiteBottomMapper;

impl WhiteBottomMapper {
    const Y_CYCLE: [Face; 4] = [Face::F, Face::L, Face::B, Face::R];

    pub fn map_face_z2(face: Face) -> Face {
        match face {
            Face::U => Face::D,
            Face::D => Face::U,
            Face::R => Face::L,
            Face::L => Face::R,
            Face::F => Face::F,
            Face::B => Face::B,
        }
    }

    pub fn map_state_z2(state: &CubeState) -> CubeState {
        let mut out = [Face::U; 54];
        for (f_idx, &src_face) in Face::ALL.iter().enumerate() {
            let dst_face = Self::map_face_z2(src_face);
            let src_base = f_idx * 9;
            let dst_base = (dst_face as usize) * 9;
            for local in 0..9 {
                out[dst_base + (8 - local)] = Self::map_face_z2(state.facelets[src_base + local]);
            }
        }
        CubeState { facelets: out }
    }

    pub fn face_in_rotated_view(base_face: Face, y_rot: i32) -> Face {
        let k = y_rot.rem_euclid(4) as usize;
        if k == 0 || base_face == Face::U || base_face == Face::D {
            return base_face;
        }
        let idx = Self::Y_CYCLE.iter().position(|&f| f == base_face).unwrap();
        Self::Y_CYCLE[(idx + k) % 4]
    }

    pub fn face_from_rotated_view(view_face: Face, y_rot: i32) -> Face {
        Self::face_in_rotated_view(view_face, -y_rot)
    }

    pub fn gan_to_view_move(gan_move: CubeMove, y_rot: i32) -> CubeMove {
        let base_face = Self::map_face_z2(gan_move.face);
        CubeMove::new(Self::face_in_rotated_view(base_face, y_rot), gan_move.amount)
    }

    pub fn view_to_gan_move(view_move: CubeMove, y_rot: i32) -> CubeMove {
        let base_face = Self::face_from_rotated_view(view_move.face, y_rot);
        CubeMove::new(Self::map_face_z2(base_face), view_move.amount)
    }

    fn rotate_state_y_once(state: &CubeState) -> CubeState {
        let mut out = [Face::U; 54];
        let remap = |c: Face| Self::face_in_rotated_view(c, 1);

        for r in 0..3 {
            for c in 0..3 {
                out[c * 3 + (2 - r)] = remap(state.facelets[r * 3 + c]);
            }
        }
        for r in 0..3 {
            for c in 0..3 {
                out[27 + (2 - c) * 3 + r] = remap(state.facelets[27 + r * 3 + c]);
            }
        }
        for (src, dst) in [
            (Face::F, Face::L),
            (Face::L, Face::B),
            (Face::B, Face::R),
            (Face::R, Face::F),
        ] {
            let s_base = (src as usize) * 9;
            let d_base = (dst as usize) * 9;
            for i in 0..9 {
                out[d_base + i] = remap(state.facelets[s_base + i]);
            }
        }
        CubeState { facelets: out }
    }

    pub fn rotate_state_y(base_state: &CubeState, y_rot: i32) -> CubeState {
        let k = y_rot.rem_euclid(4);
        let mut cur = *base_state;
        for _ in 0..k {
            cur = Self::rotate_state_y_once(&cur);
        }
        cur
    }

    pub fn gan_to_view_state(gan_state: &CubeState, y_rot: i32) -> CubeState {
        Self::rotate_state_y(&Self::map_state_z2(gan_state), y_rot)
    }

    pub fn physical_gan_face(view_face: Face, y_rot: i32) -> Face {
        Self::map_face_z2(Self::face_from_rotated_view(view_face, y_rot))
    }

    pub fn front_color_name(y_rot: i32) -> &'static str {
        Self::physical_gan_face(Face::F, y_rot).japanese_gan_color()
    }

    pub fn rotation_notation(from_y: i32, to_y: i32) -> Option<&'static str> {
        match (to_y - from_y).rem_euclid(4) {
            1 => Some("y"),
            2 => Some("y2"),
            3 => Some("y'"),
            _ => None,
        }
    }

    pub fn rotation_description(from_y: i32, to_y: i32) -> Option<String> {
        let tag = Self::rotation_notation(from_y, to_y)?;
        let front = Self::front_color_name(to_y);
        Some(match tag {
            "y" => format!("y（時計回りに90°持ち替え → {}を正面へ）", front),
            "y'" => format!("y'（反時計回りに90°持ち替え → {}を正面へ）", front),
            "y2" => format!("y2（180°持ち替え → {}を正面へ）", front),
            _ => return None,
        })
    }
}
