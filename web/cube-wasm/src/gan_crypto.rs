use crate::cube::to_kociemba_facelets;
use aes::cipher::{BlockDecrypt, BlockEncrypt, KeyInit};
use aes::Aes128;
use serde::Serialize;
use std::collections::{HashMap, VecDeque};

const GAN_KEY: [u8; 16] = [
    0x01, 0x02, 0x42, 0x28, 0x31, 0x91, 0x16, 0x07,
    0x20, 0x05, 0x18, 0x54, 0x42, 0x11, 0x12, 0x53,
];
const GAN_IV: [u8; 16] = [
    0x11, 0x03, 0x32, 0x28, 0x21, 0x01, 0x76, 0x27,
    0x20, 0x95, 0x78, 0x14, 0x32, 0x12, 0x02, 0x43,
];
const MOYU_KEY: [u8; 16] = [
    0x05, 0x12, 0x02, 0x45, 0x02, 0x01, 0x29, 0x56,
    0x12, 0x78, 0x12, 0x76, 0x81, 0x01, 0x08, 0x03,
];
const MOYU_IV: [u8; 16] = [
    0x01, 0x44, 0x28, 0x06, 0x86, 0x21, 0x22, 0x28,
    0x51, 0x05, 0x08, 0x31, 0x82, 0x02, 0x21, 0x06,
];

// MARK: - GAN AES-128-CBC Chunk Encrypter (matches gan-web-bluetooth bit-for-bit)

pub struct GanEncrypter {
    cipher: Aes128,
    iv: [u8; 16],
}

impl GanEncrypter {
    pub fn from_mac(mac: &str, is_moyu: bool) -> Result<Self, String> {
        let salt = parse_mac_salt(mac)?;
        let mut key = if is_moyu { MOYU_KEY } else { GAN_KEY };
        let mut iv = if is_moyu { MOYU_IV } else { GAN_IV };
        for i in 0..6 {
            // Exact GAN spec: modulo 0xFF (255), NOT 256!
            key[i] = ((key[i] as u16 + salt[i] as u16) % 0xFF) as u8;
            iv[i] = ((iv[i] as u16 + salt[i] as u16) % 0xFF) as u8;
        }
        let cipher = Aes128::new_from_slice(&key).map_err(|e| format!("AES init error: {}", e))?;
        Ok(Self { cipher, iv })
    }

    fn encrypt_chunk(&self, buf: &mut [u8], offset: usize) {
        let mut block = [0u8; 16];
        for i in 0..16 {
            block[i] = buf[offset + i] ^ self.iv[i];
        }
        let mut arr = block.into();
        self.cipher.encrypt_block(&mut arr);
        buf[offset..offset + 16].copy_from_slice(&arr);
    }

    fn decrypt_chunk(&self, buf: &mut [u8], offset: usize) {
        let mut block = [0u8; 16];
        block.copy_from_slice(&buf[offset..offset + 16]);
        let mut arr = block.into();
        self.cipher.decrypt_block(&mut arr);
        for i in 0..16 {
            buf[offset + i] = arr[i] ^ self.iv[i];
        }
    }

    pub fn encrypt(&self, data: &[u8]) -> Result<Vec<u8>, String> {
        if data.len() < 16 {
            return Err("Payload must be at least 16 bytes".into());
        }
        let mut res = data.to_vec();
        self.encrypt_chunk(&mut res, 0);
        if res.len() > 16 {
            let tail = res.len() - 16;
            self.encrypt_chunk(&mut res, tail);
        }
        Ok(res)
    }

    pub fn decrypt(&self, data: &[u8]) -> Result<Vec<u8>, String> {
        if data.len() < 16 {
            return Err("Payload must be at least 16 bytes".into());
        }
        let mut res = data.to_vec();
        if res.len() > 16 {
            let tail = res.len() - 16;
            self.decrypt_chunk(&mut res, tail);
        }
        self.decrypt_chunk(&mut res, 0);
        Ok(res)
    }
}

pub fn parse_mac_salt(mac: &str) -> Result<[u8; 6], String> {
    let parts: Vec<&str> = mac
        .trim()
        .split(|c| c == ':' || c == '-' || c == ' ')
        .filter(|s| !s.is_empty())
        .collect();
    if parts.len() != 6 {
        return Err(format!("MACアドレス形式が不正です: {}", mac));
    }
    let mut bytes = [0u8; 6];
    for (i, p) in parts.iter().enumerate() {
        if p.len() != 2 {
            return Err(format!("MACアドレス形式が不正です: {}", mac));
        }
        bytes[5 - i] = u8::from_str_radix(p, 16)
            .map_err(|_| format!("MACアドレス形式が不正です: {}", mac))?;
    }
    Ok(bytes)
}

/// Extracts MAC address from BLE manufacturer data bytes.
/// `has_cic_prefix`: true for raw CoreBluetooth/Bluefy DataView (2-byte CIC prefix), false for Web Bluetooth Map entry.
pub fn extract_mac_from_mfg(data: &[u8], has_cic_prefix: bool) -> Option<String> {
    let start = if has_cic_prefix { 2 } else { 0 };
    if data.len() < start + 6 {
        return None;
    }
    let end = (start + 9).min(data.len());
    let payload = &data[start..end];
    if payload.len() < 6 {
        return None;
    }
    let mut parts = Vec::with_capacity(6);
    for i in 1..=6 {
        parts.push(format!("{:02X}", payload[payload.len() - i]));
    }
    Some(parts.join(":"))
}

// MARK: - Bit View

struct BitView<'a> {
    bytes: &'a [u8],
}

impl<'a> BitView<'a> {
    fn total_bits(&self) -> usize {
        self.bytes.len() * 8
    }

    fn read_bits_be(&self, start: usize, count: usize) -> u32 {
        let mut val = 0u32;
        for i in 0..count {
            let bit_idx = start + i;
            let byte_idx = bit_idx >> 3;
            let bit_in_byte = 7 - (bit_idx & 7);
            let bit = ((self.bytes[byte_idx] >> bit_in_byte) & 1) as u32;
            val = (val << 1) | bit;
        }
        val
    }

    fn get_word(&self, start: usize, len: usize, little_endian: bool) -> u32 {
        if start + len > self.total_bits() {
            return 0;
        }
        if len <= 8 {
            self.read_bits_be(start, len)
        } else if len == 16 {
            let b0 = self.read_bits_be(start, 8);
            let b1 = self.read_bits_be(start + 8, 8);
            if little_endian {
                b0 | (b1 << 8)
            } else {
                (b0 << 8) | b1
            }
        } else if len == 32 {
            let b0 = self.read_bits_be(start, 8);
            let b1 = self.read_bits_be(start + 8, 8);
            let b2 = self.read_bits_be(start + 16, 8);
            let b3 = self.read_bits_be(start + 24, 8);
            if little_endian {
                b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
            } else {
                (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
            }
        } else {
            0
        }
    }
}

fn decode_signed_mag16(raw: u32) -> f64 {
    let sign = if (raw >> 15) == 1 { -1.0 } else { 1.0 };
    sign * ((raw & 0x7FFF) as f64) / 32767.0
}

fn move_notation(face: usize, dir: usize) -> String {
    const FACES: [char; 6] = ['U', 'R', 'F', 'D', 'L', 'B'];
    let f = FACES[face];
    if dir == 1 {
        format!("{}'", f)
    } else {
        f.to_string()
    }
}

// MARK: - Decoded Event Models

#[derive(Debug, Clone, Serialize)]
#[serde(tag = "type", rename_all = "SCREAMING_SNAKE_CASE")]
pub enum GanDecodedEvent {
    Move {
        #[serde(rename = "move")]
        mv: String,
        serial: u32,
        #[serde(rename = "cubeTimestampMs")]
        cube_timestamp_ms: Option<i64>,
        #[serde(rename = "timestampMs")]
        timestamp_ms: i64,
    },
    Facelets {
        facelets: String,
        serial: u32,
        #[serde(rename = "timestampMs")]
        timestamp_ms: i64,
    },
    Gyro {
        x: f64,
        y: f64,
        z: f64,
        w: f64,
        #[serde(rename = "timestampMs")]
        timestamp_ms: i64,
    },
    Battery {
        level: u32,
        #[serde(rename = "timestampMs")]
        timestamp_ms: i64,
    },
    Hardware {
        #[serde(rename = "hardwareName")]
        hardware_name: String,
        #[serde(rename = "hardwareVersion")]
        hardware_version: String,
        #[serde(rename = "softwareVersion")]
        software_version: String,
        #[serde(rename = "productDate")]
        product_date: Option<String>,
        #[serde(rename = "gyroSupported")]
        gyro_supported: bool,
    },
    Disconnect {
        #[serde(rename = "timestampMs")]
        timestamp_ms: i64,
    },
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DecodeResult {
    pub events: Vec<GanDecodedEvent>,
    /// Optional encrypted command bytes to write back (e.g. MOVE_HISTORY recovery or FACELETS resync)
    pub outbound_commands: Vec<Vec<u8>>,
}

#[derive(Debug, Clone)]
struct BufferedMove {
    mv: String,
    serial: u32,
    cube_ts: Option<i64>,
    ts: i64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GanGen {
    Gen2,
    Gen3,
    Gen4,
}

pub struct GanProtocolSession {
    gen: GanGen,
    encrypter: GanEncrypter,
    serial: i32,
    last_serial: i32,
    last_local_ts: Option<i64>,
    last_history_req_ms: i64,
    move_buffer: VecDeque<BufferedMove>,
    hw_info: HashMap<u32, String>,
    gyro_observed: bool,
    hw_emitted: bool,
    gen2_cube_ts: i64,
    gen2_last_move_ts: i64,
}

impl GanProtocolSession {
    pub fn new(mac: &str, gen_str: &str, is_moyu: bool) -> Result<Self, String> {
        let gen = match gen_str.to_lowercase().as_str() {
            "gen2" => GanGen::Gen2,
            "gen3" => GanGen::Gen3,
            "gen4" => GanGen::Gen4,
            _ => return Err(format!("Unsupported generation: {}", gen_str)),
        };
        let encrypter = GanEncrypter::from_mac(mac, is_moyu)?;
        Ok(Self {
            gen,
            encrypter,
            serial: -1,
            last_serial: -1,
            last_local_ts: None,
            last_history_req_ms: 0,
            move_buffer: VecDeque::new(),
            hw_info: HashMap::new(),
            gyro_observed: false,
            hw_emitted: false,
            gen2_cube_ts: 0,
            gen2_last_move_ts: 0,
        })
    }

    pub fn create_encrypted_command(&mut self, cmd: &str) -> Result<Vec<u8>, String> {
        let plain = match self.gen {
            GanGen::Gen4 => {
                let mut m = vec![0u8; 20];
                match cmd {
                    "REQUEST_FACELETS" => m[0..6].copy_from_slice(&[0xDD, 0x04, 0x00, 0xED, 0x00, 0x00]),
                    "REQUEST_HARDWARE" => {
                        self.hw_info.clear();
                        self.hw_emitted = false;
                        m[0..5].copy_from_slice(&[0xDF, 0x03, 0x00, 0x00, 0x00]);
                    }
                    "REQUEST_BATTERY" => m[0..6].copy_from_slice(&[0xDD, 0x04, 0x00, 0xEF, 0x00, 0x00]),
                    "REQUEST_RESET" => m[0..16].copy_from_slice(&[
                        0xD2, 0x0D, 0x05, 0x39, 0x77, 0x00, 0x00, 0x01,
                        0x23, 0x45, 0x67, 0x89, 0xAB, 0x00, 0x00, 0x00,
                    ]),
                    _ => return Err(format!("Unknown command: {}", cmd)),
                }
                m
            }
            GanGen::Gen3 => {
                let mut m = vec![0u8; 16];
                match cmd {
                    "REQUEST_FACELETS" => m[0..2].copy_from_slice(&[0x68, 0x01]),
                    "REQUEST_HARDWARE" => m[0..2].copy_from_slice(&[0x68, 0x04]),
                    "REQUEST_BATTERY" => m[0..2].copy_from_slice(&[0x68, 0x07]),
                    "REQUEST_RESET" => m.copy_from_slice(&[
                        0x68, 0x05, 0x05, 0x39, 0x77, 0x00, 0x00, 0x01,
                        0x23, 0x45, 0x67, 0x89, 0xAB, 0x00, 0x00, 0x00,
                    ]),
                    _ => return Err(format!("Unknown command: {}", cmd)),
                }
                m
            }
            GanGen::Gen2 => {
                let mut m = vec![0u8; 20];
                match cmd {
                    "REQUEST_FACELETS" => m[0] = 0x04,
                    "REQUEST_HARDWARE" => m[0] = 0x05,
                    "REQUEST_BATTERY" => m[0] = 0x09,
                    "REQUEST_RESET" => m[0..12].copy_from_slice(&[
                        0x0A, 0x05, 0x39, 0x77, 0x00, 0x00, 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB,
                    ]),
                    _ => return Err(format!("Unknown command: {}", cmd)),
                }
                m
            }
        };
        self.encrypter.encrypt(&plain)
    }

    fn make_history_cmd(&mut self, serial: u32, count: u32, now_ms: i64) -> Option<Vec<u8>> {
        if now_ms - self.last_history_req_ms < 300 {
            return None;
        }
        self.last_history_req_ms = now_ms;
        let mut s = serial & 0xFF;
        let mut c = count;
        if s % 2 == 0 {
            s = s.wrapping_sub(1) & 0xFF;
        }
        if c % 2 == 1 {
            c += 1;
        }
        c = c.min(s + 1);
        if c == 0 {
            return None;
        }
        let plain = match self.gen {
            GanGen::Gen4 => {
                let mut m = vec![0u8; 20];
                m[0..6].copy_from_slice(&[0xD1, 0x04, s as u8, 0, c as u8, 0]);
                m
            }
            GanGen::Gen3 => {
                let mut m = vec![0u8; 16];
                m[0..6].copy_from_slice(&[0x68, 0x03, s as u8, 0, c as u8, 0]);
                m
            }
            GanGen::Gen2 => return None,
        };
        self.encrypter.encrypt(&plain).ok()
    }

    fn evict_buffer(&mut self, allow_req: bool, now_ms: i64, outbound: &mut Vec<Vec<u8>>) -> Vec<GanDecodedEvent> {
        let mut evicted = Vec::new();
        while let Some(head) = self.move_buffer.front().cloned() {
            let diff = if self.last_serial == -1 {
                1
            } else {
                (head.serial as i32 - self.last_serial) & 0xFF
            };
            if diff == 0 || diff >= 240 {
                // Duplicate or stale out-of-order serial — drop cleanly without emitting or stalling!
                self.move_buffer.pop_front();
                continue;
            }
            if diff > 1 {
                // If head has been stuck waiting for MOVE_HISTORY > 400ms, flush & resync rather than freezing
                if now_ms - head.ts > 400 {
                    while let Some(m) = self.move_buffer.pop_front() {
                        let d = (m.serial as i32 - self.last_serial) & 0xFF;
                        if d == 0 || d >= 240 {
                            continue;
                        }
                        self.last_serial = m.serial as i32;
                        evicted.push(GanDecodedEvent::Move {
                            mv: m.mv,
                            serial: m.serial,
                            cube_timestamp_ms: m.cube_ts,
                            timestamp_ms: m.ts,
                        });
                    }
                    if let Ok(sync_cmd) = self.create_encrypted_command("REQUEST_FACELETS") {
                        outbound.push(sync_cmd);
                    }
                    break;
                }
                if allow_req {
                    if let Some(cmd) = self.make_history_cmd(head.serial, diff as u32, now_ms) {
                        outbound.push(cmd);
                    }
                }
                break;
            } else {
                self.move_buffer.pop_front();
                self.last_serial = head.serial as i32;
                evicted.push(GanDecodedEvent::Move {
                    mv: head.mv,
                    serial: head.serial,
                    cube_timestamp_ms: head.cube_ts,
                    timestamp_ms: head.ts,
                });
            }
        }
        // Stability fix: never forcibly disconnect; flush & resync facelets instead!
        if self.move_buffer.len() > 12 {
            if let Some(newest) = self.move_buffer.back() {
                self.last_serial = newest.serial as i32;
            }
            self.move_buffer.clear();
            if let Ok(sync_cmd) = self.create_encrypted_command("REQUEST_FACELETS") {
                outbound.push(sync_cmd);
            }
        }
        evicted
    }

    fn is_serial_in_range(start: i32, end: i32, serial: i32, closed_start: bool, closed_end: bool) -> bool {
        ((end - start) & 0xFF) >= ((serial - start) & 0xFF)
            && (closed_start || ((start - serial) & 0xFF) > 0)
            && (closed_end || ((end - serial) & 0xFF) > 0)
    }

    fn inject_missed(&mut self, m: BufferedMove) {
        if let Some(head) = self.move_buffer.front() {
            if self.move_buffer.iter().any(|e| e.serial == m.serial) {
                return;
            }
            if !Self::is_serial_in_range(self.last_serial, head.serial as i32, m.serial as i32, false, false) {
                return;
            }
            if m.serial as i32 == ((head.serial as i32 - 1) & 0xFF) {
                self.move_buffer.push_front(m);
            }
        } else if Self::is_serial_in_range(self.last_serial, self.serial, m.serial as i32, false, true) {
            self.move_buffer.push_front(m);
        }
    }

    pub fn decode_packet(&mut self, encrypted: &[u8], timestamp_ms: i64) -> Result<DecodeResult, String> {
        let decrypted = self.encrypter.decrypt(encrypted)?;
        Ok(self.decode_decrypted(&decrypted, timestamp_ms))
    }

    pub fn decode_decrypted(&mut self, decrypted: &[u8], timestamp_ms: i64) -> DecodeResult {
        match self.gen {
            GanGen::Gen4 => self.handle_gen4(decrypted, timestamp_ms),
            GanGen::Gen3 => self.handle_gen3(decrypted, timestamp_ms),
            GanGen::Gen2 => self.handle_gen2(decrypted, timestamp_ms),
        }
    }

    fn handle_gen4(&mut self, data: &[u8], ts: i64) -> DecodeResult {
        let msg = BitView { bytes: data };
        let event_type = msg.get_word(0, 8, false);
        let data_len = msg.get_word(8, 8, false) as usize;
        let mut events = Vec::new();
        let mut outbound = Vec::new();

        match event_type {
            0x01 => {
                // MOVE — require valid payload length and prior cryptographically valid FACELETS sync
                if self.last_serial != -1 && (7..=18).contains(&data_len) {
                    self.last_local_ts = Some(ts);
                    let cube_ts = msg.get_word(16, 32, true) as i64;
                    let ser = msg.get_word(48, 16, true);
                    self.serial = (ser & 0xFF) as i32;
                    let dir = msg.get_word(64, 2, false) as usize;
                    let face_bits = msg.get_word(66, 6, false);
                    let face_map = [2, 32, 8, 1, 16, 4];
                    if let Some(face) = face_map.iter().position(|&v| v == face_bits) {
                        let ser8 = ser & 0xFF;
                        let is_dup = (ser8 as i32) == self.last_serial
                            || self.move_buffer.iter().any(|m| m.serial == ser8);
                        if dir <= 1 && !is_dup {
                            self.move_buffer.push_back(BufferedMove {
                                mv: move_notation(face, dir),
                                serial: ser8,
                                cube_ts: Some(cube_ts),
                                ts,
                            });
                        }
                    }
                    events.extend(self.evict_buffer(true, ts, &mut outbound));
                }
            }
            0xD1 => {
                // MOVE_HISTORY
                let start_ser = msg.get_word(16, 8, false) as i32;
                let count = data_len.saturating_sub(1) * 2;
                let hist_map = [1, 5, 3, 0, 4, 2];
                for i in 0..count {
                    if 28 + 4 * i > msg.total_bits() {
                        break;
                    }
                    let fb = msg.get_word(24 + 4 * i, 3, false);
                    let dir = msg.get_word(27 + 4 * i, 1, false) as usize;
                    if let Some(face) = hist_map.iter().position(|&v| v == fb) {
                        self.inject_missed(BufferedMove {
                            mv: move_notation(face, dir),
                            serial: ((start_ser - i as i32) & 0xFF) as u32,
                            cube_ts: None,
                            ts,
                        });
                    }
                }
                events.extend(self.evict_buffer(false, ts, &mut outbound));
            }
            0xED => {
                // FACELETS — validate full 8-corner / 12-edge permutation BEFORE updating serial!
                // This prevents random garbage bytes from a wrong MAC from ever initializing `last_serial`.
                let (mut cp, mut co, mut ep, mut eo) = ([0usize; 8], [0usize; 8], [0usize; 12], [0usize; 12]);
                let (mut cp_sum, mut co_sum) = (0usize, 0usize);
                for i in 0..7 {
                    cp[i] = msg.get_word(32 + i * 3, 3, false) as usize;
                    co[i] = msg.get_word(53 + i * 2, 2, false) as usize;
                    cp_sum += cp[i];
                    co_sum += co[i];
                }
                if cp_sum <= 28 {
                    cp[7] = 28 - cp_sum;
                    co[7] = (3 - (co_sum % 3)) % 3;
                    let (mut ep_sum, mut eo_sum) = (0usize, 0usize);
                    for i in 0..11 {
                        ep[i] = msg.get_word(69 + i * 4, 4, false) as usize;
                        eo[i] = msg.get_word(113 + i, 1, false) as usize;
                        ep_sum += ep[i];
                        eo_sum += eo[i];
                    }
                    if ep_sum <= 66 {
                        ep[11] = 66 - ep_sum;
                        eo[11] = (2 - (eo_sum % 2)) % 2;
                        if let Some(facelets) = to_kociemba_facelets(&cp, &co, &ep, &eo) {
                            let ser = msg.get_word(16, 16, true);
                            self.serial = (ser & 0xFF) as i32;
                            if self.last_serial != -1 {
                                if let Some(last_local) = self.last_local_ts {
                                    if ts - last_local > 500 {
                                        let diff = (self.serial - self.last_serial) & 0xFF;
                                        if diff > 0 && self.serial != 0 {
                                            let start_s = self
                                                .move_buffer
                                                .front()
                                                .map(|m| m.serial)
                                                .unwrap_or(((self.serial + 1) & 0xFF) as u32);
                                            if let Some(cmd) = self.make_history_cmd(start_s, (diff + 1) as u32, ts) {
                                                outbound.push(cmd);
                                            }
                                        }
                                    }
                                }
                            } else {
                                self.last_serial = self.serial;
                            }
                            events.push(GanDecodedEvent::Facelets {
                                facelets,
                                serial: ser & 0xFF,
                                timestamp_ms: ts,
                            });
                        }
                    }
                }
            }
            0xFA..=0xFE => {
                match event_type {
                    0xFA => {
                        let y = msg.get_word(24, 16, true);
                        let m = msg.get_word(40, 8, false);
                        let d = msg.get_word(48, 8, false);
                        self.hw_info.insert(event_type, format!("{:04}-{:02}-{:02}", y, m, d));
                    }
                    0xFC => {
                        let max_chars = ((msg.total_bits().saturating_sub(24)) / 8).min(data_len.saturating_sub(1));
                        let mut bytes = Vec::new();
                        for i in 0..max_chars {
                            let b = msg.get_word(24 + i * 8, 8, false) as u8;
                            if b != 0 {
                                bytes.push(b);
                            }
                        }
                        self.hw_info
                            .insert(event_type, String::from_utf8_lossy(&bytes).to_string());
                    }
                    0xFD => {
                        let maj = msg.get_word(24, 4, false);
                        let min = msg.get_word(28, 4, false);
                        self.hw_info.insert(event_type, format!("{}.{}", maj, min));
                    }
                    0xFE => {
                        let maj = msg.get_word(24, 4, false);
                        let min = msg.get_word(28, 4, false);
                        self.hw_info.insert(event_type, format!("{}.{}", maj, min));
                    }
                    _ => {}
                }
                if self.hw_info.len() == 4 {
                    self.hw_emitted = true;
                    events.push(self.build_gen4_hw());
                }
            }
            0xEC => {
                // GYRO — verify unit quaternion norm & payload length to reject wrong-MAC garbage!
                if (8..=18).contains(&data_len) {
                    let qw = msg.get_word(16, 16, false);
                    let qx = msg.get_word(32, 16, false);
                    let qy = msg.get_word(48, 16, false);
                    let qz = msg.get_word(64, 16, false);
                    let x = decode_signed_mag16(qx);
                    let y = decode_signed_mag16(qy);
                    let z = decode_signed_mag16(qz);
                    let w = decode_signed_mag16(qw);
                    let norm_sq = x * x + y * y + z * z + w * w;
                    if (0.85..=1.15).contains(&norm_sq) {
                        let first = !self.gyro_observed;
                        self.gyro_observed = true;
                        events.push(GanDecodedEvent::Gyro {
                            x,
                            y,
                            z,
                            w,
                            timestamp_ms: ts,
                        });
                        if first && self.hw_emitted && self.hw_info.len() == 4 {
                            events.push(self.build_gen4_hw());
                        }
                    }
                }
            }
            0xEF => {
                // BATTERY
                if (1..=18).contains(&data_len) {
                    let bit_pos = 8 + data_len * 8;
                    if bit_pos + 8 <= msg.total_bits() {
                        let raw_level = msg.get_word(bit_pos, 8, false);
                        if raw_level <= 100 {
                            events.push(GanDecodedEvent::Battery { level: raw_level, timestamp_ms: ts });
                        }
                    }
                }
            }
            0xEA => {
                events.push(GanDecodedEvent::Disconnect { timestamp_ms: ts });
            }
            _ => {}
        }

        DecodeResult { events, outbound_commands: outbound }
    }

    fn build_gen4_hw(&self) -> GanDecodedEvent {
        let name = self.hw_info.get(&0xFC).cloned().unwrap_or_else(|| "GAN Gen4".into());
        let known_gyro = name.contains("GAN12ui") || name.contains("GAN14") || name.contains("i4");
        GanDecodedEvent::Hardware {
            hardware_name: name,
            hardware_version: self.hw_info.get(&0xFE).cloned().unwrap_or_else(|| "?".into()),
            software_version: self.hw_info.get(&0xFD).cloned().unwrap_or_else(|| "?".into()),
            product_date: self.hw_info.get(&0xFA).cloned(),
            gyro_supported: self.gyro_observed || known_gyro,
        }
    }

    fn handle_gen3(&mut self, data: &[u8], ts: i64) -> DecodeResult {
        let msg = BitView { bytes: data };
        let magic = msg.get_word(0, 8, false);
        let event_type = msg.get_word(8, 8, false);
        let data_len = msg.get_word(16, 8, false) as usize;
        let mut events = Vec::new();
        let mut outbound = Vec::new();
        if magic != 0x55 || data_len == 0 {
            return DecodeResult { events, outbound_commands: outbound };
        }
        match event_type {
            0x01 => {
                if self.last_serial != -1 {
                    self.last_local_ts = Some(ts);
                    let cube_ts = msg.get_word(24, 32, true) as i64;
                    let ser = msg.get_word(56, 16, true);
                    self.serial = (ser & 0xFF) as i32;
                    let dir = msg.get_word(72, 2, false) as usize;
                    let fb = msg.get_word(74, 6, false);
                    let fmap = [2, 32, 8, 1, 16, 4];
                    if let Some(face) = fmap.iter().position(|&v| v == fb) {
                        let ser8 = ser & 0xFF;
                        let is_dup = (ser8 as i32) == self.last_serial
                            || self.move_buffer.iter().any(|m| m.serial == ser8);
                        if dir <= 1 && !is_dup {
                            self.move_buffer.push_back(BufferedMove {
                                mv: move_notation(face, dir),
                                serial: ser8,
                                cube_ts: Some(cube_ts),
                                ts,
                            });
                        }
                    }
                    events.extend(self.evict_buffer(true, ts, &mut outbound));
                }
            }
            0x06 => {
                let start_ser = msg.get_word(24, 8, false) as i32;
                let count = data_len.saturating_sub(1) * 2;
                let hmap = [1, 5, 3, 0, 4, 2];
                for i in 0..count {
                    if 36 + 4 * i > msg.total_bits() { break; }
                    let fb = msg.get_word(32 + 4 * i, 3, false);
                    let dir = msg.get_word(35 + 4 * i, 1, false) as usize;
                    if let Some(face) = hmap.iter().position(|&v| v == fb) {
                        self.inject_missed(BufferedMove {
                            mv: move_notation(face, dir),
                            serial: ((start_ser - i as i32) & 0xFF) as u32,
                            cube_ts: None,
                            ts,
                        });
                    }
                }
                events.extend(self.evict_buffer(false, ts, &mut outbound));
            }
            0x02 => {
                let ser = msg.get_word(24, 16, true);
                self.serial = (ser & 0xFF) as i32;
                if self.last_serial == -1 {
                    self.last_serial = self.serial;
                }
                let (mut cp, mut co, mut ep, mut eo) = ([0usize; 8], [0usize; 8], [0usize; 12], [0usize; 12]);
                let (mut cp_sum, mut co_sum) = (0usize, 0usize);
                for i in 0..7 {
                    cp[i] = msg.get_word(40 + i * 3, 3, false) as usize;
                    co[i] = msg.get_word(61 + i * 2, 2, false) as usize;
                    cp_sum += cp[i];
                    co_sum += co[i];
                }
                if cp_sum <= 28 {
                    cp[7] = 28 - cp_sum;
                    co[7] = (3 - (co_sum % 3)) % 3;
                    let (mut ep_sum, mut eo_sum) = (0usize, 0usize);
                    for i in 0..11 {
                        ep[i] = msg.get_word(77 + i * 4, 4, false) as usize;
                        eo[i] = msg.get_word(121 + i, 1, false) as usize;
                        ep_sum += ep[i];
                        eo_sum += eo[i];
                    }
                    if ep_sum <= 66 {
                        ep[11] = 66 - ep_sum;
                        eo[11] = (2 - (eo_sum % 2)) % 2;
                        if let Some(facelets) = to_kociemba_facelets(&cp, &co, &ep, &eo) {
                            events.push(GanDecodedEvent::Facelets {
                                facelets,
                                serial: ser & 0xFF,
                                timestamp_ms: ts,
                            });
                        }
                    }
                }
            }
            0x10 => {
                let level = msg.get_word(24, 8, false).min(100);
                events.push(GanDecodedEvent::Battery { level, timestamp_ms: ts });
            }
            0x11 => events.push(GanDecodedEvent::Disconnect { timestamp_ms: ts }),
            _ => {}
        }
        DecodeResult { events, outbound_commands: outbound }
    }

    fn handle_gen2(&mut self, data: &[u8], ts: i64) -> DecodeResult {
        let msg = BitView { bytes: data };
        let event_type = msg.get_word(0, 4, false);
        let mut events = Vec::new();
        match event_type {
            0x01 => {
                let qw = msg.get_word(4, 16, false);
                let qx = msg.get_word(20, 16, false);
                let qy = msg.get_word(36, 16, false);
                let qz = msg.get_word(52, 16, false);
                events.push(GanDecodedEvent::Gyro {
                    x: decode_signed_mag16(qx),
                    y: decode_signed_mag16(qy),
                    z: decode_signed_mag16(qz),
                    w: decode_signed_mag16(qw),
                    timestamp_ms: ts,
                });
            }
            0x02 => {
                if self.last_serial != -1 {
                    let ser = msg.get_word(4, 8, false) as i32;
                    let diff = ((ser - self.last_serial) & 0xFF).min(7);
                    self.last_serial = ser;
                    if diff > 0 {
                        for i in (0..diff as usize).rev() {
                            let face = msg.get_word(12 + 5 * i, 4, false) as usize;
                            let dir = msg.get_word(16 + 5 * i, 1, false) as usize;
                            let mut elapsed = msg.get_word(47 + 16 * i, 16, false) as i64;
                            if elapsed == 0 {
                                elapsed = (ts - self.gen2_last_move_ts).max(0);
                            }
                            self.gen2_cube_ts += elapsed;
                            if face < 6 {
                                events.push(GanDecodedEvent::Move {
                                    mv: move_notation(face, dir),
                                    serial: ((ser - i as i32) & 0xFF) as u32,
                                    cube_timestamp_ms: Some(self.gen2_cube_ts),
                                    timestamp_ms: ts,
                                });
                            }
                        }
                        self.gen2_last_move_ts = ts;
                    }
                }
            }
            0x04 => {
                let ser = msg.get_word(4, 8, false);
                if self.last_serial == -1 {
                    self.last_serial = ser as i32;
                }
                let (mut cp, mut co, mut ep, mut eo) = ([0usize; 8], [0usize; 8], [0usize; 12], [0usize; 12]);
                let (mut cp_sum, mut co_sum) = (0usize, 0usize);
                for i in 0..7 {
                    cp[i] = msg.get_word(12 + i * 3, 3, false) as usize;
                    co[i] = msg.get_word(33 + i * 2, 2, false) as usize;
                    cp_sum += cp[i];
                    co_sum += co[i];
                }
                if cp_sum <= 28 {
                    cp[7] = 28 - cp_sum;
                    co[7] = (3 - (co_sum % 3)) % 3;
                    let (mut ep_sum, mut eo_sum) = (0usize, 0usize);
                    for i in 0..11 {
                        ep[i] = msg.get_word(47 + i * 4, 4, false) as usize;
                        eo[i] = msg.get_word(91 + i, 1, false) as usize;
                        ep_sum += ep[i];
                        eo_sum += eo[i];
                    }
                    if ep_sum <= 66 {
                        ep[11] = 66 - ep_sum;
                        eo[11] = (2 - (eo_sum % 2)) % 2;
                        if let Some(facelets) = to_kociemba_facelets(&cp, &co, &ep, &eo) {
                            events.push(GanDecodedEvent::Facelets {
                                facelets,
                                serial: ser,
                                timestamp_ms: ts,
                            });
                        }
                    }
                }
            }
            0x09 => {
                let level = msg.get_word(8, 8, false).min(100);
                events.push(GanDecodedEvent::Battery { level, timestamp_ms: ts });
            }
            0x0D => events.push(GanDecodedEvent::Disconnect { timestamp_ms: ts }),
            _ => {}
        }
        DecodeResult { events, outbound_commands: vec![] }
    }
}
