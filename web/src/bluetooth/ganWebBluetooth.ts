import {
  ensureCubeWasm,
  extract_mac_from_manufacturer_data,
  WasmGanSession,
} from '../wasm/cubeEngine';

// GAN Protocol UUIDs
const GAN_GEN2_SERVICE = '6e400001-b5a3-f393-e0a9-e50e24dc4179';
const GAN_GEN2_CMD = '28be4a4a-cd67-11e9-a32f-2a2ae2dbcce4';
const GAN_GEN2_STATE = '28be4cb6-cd67-11e9-a32f-2a2ae2dbcce4';

const GAN_GEN3_SERVICE = '8653000a-43e6-47b7-9cb0-5fc21d4ae340';
const GAN_GEN3_CMD = '8653000c-43e6-47b7-9cb0-5fc21d4ae340';
const GAN_GEN3_STATE = '8653000b-43e6-47b7-9cb0-5fc21d4ae340';

const GAN_GEN4_SERVICE = '00000010-0000-fff7-fff6-fff5fff4fff0';
const GAN_GEN4_CMD = '0000fff5-0000-1000-8000-00805f9b34fb';
const GAN_GEN4_STATE = '0000fff6-0000-1000-8000-00805f9b34fb';

const GAN_CIC_LIST = Array.from({ length: 256 }, (_, i) => (i << 8) | 0x01);

export interface GanQuaternion {
  x: number;
  y: number;
  z: number;
  w: number;
}

export interface GanHardwareInfo {
  hardwareName: string;
  hardwareVersion: string;
  softwareVersion: string;
  productDate?: string | null;
  gyroSupported: boolean;
}

export type GanEvent =
  | { type: 'MOVE'; move: string; serial: number; cubeTimestampMs?: number | null; timestampMs: number }
  | { type: 'FACELETS'; facelets: string; serial: number; timestampMs: number }
  | { type: 'GYRO'; x: number; y: number; z: number; w: number; timestampMs: number }
  | { type: 'BATTERY'; level: number; timestampMs: number }
  | { type: 'HARDWARE'; hardwareName: string; hardwareVersion: string; softwareVersion: string; productDate?: string | null; gyroSupported: boolean }
  | { type: 'DISCONNECT'; timestampMs: number };

interface DecodeResult {
  events: GanEvent[];
  outboundCommands: number[][];
}

export interface BluetoothSnapshot {
  supported: boolean;
  connected: boolean;
  connecting: boolean;
  deviceName: string | null;
  macAddress: string | null;
  generation: 'Gen4' | 'Gen3' | 'Gen2' | null;
  batteryLevel: number | null;
  hardwareInfo: GanHardwareInfo | null;
  gyroActive: boolean;
  error: string | null;
  logs: string[];
}

const SAVED_MACS_KEY = 'gan_cube_studio_saved_macs';

function loadSavedMacs(): Record<string, string> {
  try {
    return JSON.parse(localStorage.getItem(SAVED_MACS_KEY) || '{}');
  } catch {
    return {};
  }
}

function saveMacForDevice(deviceId: string, mac: string) {
  const map = loadSavedMacs();
  map[deviceId] = mac.toUpperCase();
  localStorage.setItem(SAVED_MACS_KEY, JSON.stringify(map));
}

export interface CubeMoveAnimation {
  move: string;
  beforeFacelets: string;
  afterFacelets: string;
  id: number;
}

type SnapshotListener = (snap: BluetoothSnapshot) => void;
type EventListener = (event: GanEvent) => void;
type GyroListener = (q: GanQuaternion) => void;
type MoveAnimListener = (anim: CubeMoveAnimation) => void;

export type MacPromptCallback = (deviceName: string, initialValue: string) => Promise<string | null>;

/**
 * Web Bluetooth driver for GAN i4 Maglev (Gen4) + Gen3 / Gen2 cubes.
 * Uses our Rust WASM `WasmGanSession` for AES-128-CBC encryption and bit-level packet decoding.
 * Routes 60Hz gyro updates directly to subscribers without triggering React state re-renders.
 */
export class GanWebBluetoothDriver {
  private snapshot: BluetoothSnapshot;
  private snapListeners = new Set<SnapshotListener>();
  private eventListeners = new Set<EventListener>();
  private gyroListeners = new Set<GyroListener>();
  private moveAnimListeners = new Set<MoveAnimListener>();
  public latestGyro: GanQuaternion = { x: 0, y: 0, z: 0, w: 1 };

  private device: BluetoothDevice | null = null;
  private cmdChar: BluetoothRemoteGATTCharacteristic | null = null;
  private stateChar: BluetoothRemoteGATTCharacteristic | null = null;
  private wasmSession: WasmGanSession | null = null;

  private writeQueue: Uint8Array[] = [];
  private isDraining = false;
  private keepAliveTimer: number | null = null;
  private unrecognizedCount = 0;

  constructor() {
    const supported = typeof navigator !== 'undefined' && 'bluetooth' in navigator;
    this.snapshot = {
      supported,
      connected: false,
      connecting: false,
      deviceName: null,
      macAddress: null,
      generation: null,
      batteryLevel: null,
      hardwareInfo: null,
      gyroActive: false,
      error: null,
      logs: [],
    };
  }

  getSnapshot(): BluetoothSnapshot {
    return this.snapshot;
  }

  subscribeSnapshot(fn: SnapshotListener): () => void {
    this.snapListeners.add(fn);
    return () => this.snapListeners.delete(fn);
  }

  subscribeEvents(fn: EventListener): () => void {
    this.eventListeners.add(fn);
    return () => this.eventListeners.delete(fn);
  }

  subscribeGyro(fn: GyroListener): () => void {
    this.gyroListeners.add(fn);
    return () => this.gyroListeners.delete(fn);
  }

  subscribeMoveAnimation(fn: MoveAnimListener): () => void {
    this.moveAnimListeners.add(fn);
    return () => this.moveAnimListeners.delete(fn);
  }

  emitMoveAnimation(anim: CubeMoveAnimation) {
    for (const l of this.moveAnimListeners) l(anim);
  }

  private update(patch: Partial<BluetoothSnapshot>) {
    this.snapshot = { ...this.snapshot, ...patch };
    for (const l of this.snapListeners) l(this.snapshot);
  }

  private log(msg: string) {
    const now = new Date();
    const ts = now.toTimeString().slice(0, 8);
    const nextLogs = [`[${ts}] ${msg}`, ...this.snapshot.logs].slice(0, 120);
    this.update({ logs: nextLogs });
  }

  private async tryAutoExtractMac(device: BluetoothDevice): Promise<string | null> {
    const devAny = device as unknown as {
      watchAdvertisements?: (opts?: { signal?: AbortSignal }) => Promise<void>;
      addEventListener: (name: string, fn: (e: unknown) => void) => void;
      removeEventListener: (name: string, fn: (e: unknown) => void) => void;
    };
    if (typeof devAny.watchAdvertisements !== 'function') {
      return null;
    }
    return new Promise<string | null>((resolve) => {
      const controller = new AbortController();
      let settled = false;
      const finish = (mac: string | null) => {
        if (settled) return;
        settled = true;
        devAny.removeEventListener('advertisementreceived', onAdv);
        controller.abort();
        clearTimeout(timer);
        resolve(mac);
      };
      const onAdv = (evt: unknown) => {
        const mfg = (evt as { manufacturerData?: Map<number, DataView> | DataView }).manufacturerData;
        if (!mfg) return;
        if (mfg instanceof DataView) {
          const bytes = new Uint8Array(mfg.buffer, mfg.byteOffset, mfg.byteLength);
          const mac = extract_mac_from_manufacturer_data(bytes, true);
          if (mac) finish(mac);
          return;
        }
        if (typeof mfg.has === 'function') {
          for (const cic of GAN_CIC_LIST) {
            if (mfg.has(cic)) {
              const dv = mfg.get(cic);
              if (dv) {
                const bytes = new Uint8Array(dv.buffer, dv.byteOffset, dv.byteLength);
                const mac = extract_mac_from_manufacturer_data(bytes, false);
                if (mac) {
                  finish(mac);
                  return;
                }
              }
            }
          }
        }
      };
      const timer = window.setTimeout(() => finish(null), 4000);
      devAny.addEventListener('advertisementreceived', onAdv);
      devAny.watchAdvertisements?.({ signal: controller.signal }).catch(() => finish(null));
    });
  }

  private normalizeMac(raw: string): string | null {
    const cleaned = raw.trim().replace(/[-.\s]/g, ':').toUpperCase();
    const hexOnly = cleaned.replace(/:/g, '');
    if (!/^[0-9A-F]{12}$/.test(hexOnly)) return null;
    return hexOnly.match(/.{2}/g)!.join(':');
  }

  private formatConnectionError(err: unknown): string {
    const name = err instanceof DOMException || err instanceof Error ? err.name : '';
    const rawMsg = err instanceof Error ? err.message : String(err);

    if (name === 'NotFoundError') {
      if (rawMsg.toLowerCase().includes('cancelled') || rawMsg.toLowerCase().includes('canceled')) {
        return 'Bluetooth デバイス選択がキャンセルされたか、このブラウザ（エディタ内蔵プレビュー等）では選択ダイアログが開けません。Google Chrome / Edge で http://localhost:5173/ を開いてお試しください。';
      }
      return `Bluetooth デバイスが見つかりませんでした（${rawMsg}）。キューブを1回回してスリープ解除し、他のアプリ（ネイティブ版アプリや Cube Station）の接続を切ってから再試行してください。`;
    }
    if (name === 'SecurityError' || name === 'NotAllowedError') {
      return `Bluetooth へのアクセスが拒否されました（${rawMsg}）。Google Chrome で開き、macOS の「システム設定 → プライバシーとセキュリティ → Bluetooth」で Chrome が許可されているか確認してください。`;
    }
    if (name === 'NetworkError') {
      return `キューブとの GATT 接続に失敗しました（${rawMsg}）。キューブの面を1回回してスリープ解除し、他のアプリ（GAN Cube Studio ネイティブ版・Cube Station 等）が接続中でないか確認してください。`;
    }
    return rawMsg;
  }

  async connect(
    promptForMac: MacPromptCallback,
    options?: { acceptAllDevices?: boolean },
  ): Promise<void> {
    if (!this.snapshot.supported) {
      this.update({
        error:
          'このブラウザは Web Bluetooth 非対応です。エディタ内蔵ブラウザではなく Google Chrome / Edge（iPad は Bluefy）で http://localhost:5173/ を開いてください。',
      });
      return;
    }

    this.update({ connecting: true, error: null });
    this.log(
      options?.acceptAllDevices
        ? 'Web Bluetooth 全デバイス選択ダイアログを開いています...'
        : 'Web Bluetooth デバイス選択ダイアログを開いています...',
    );

    try {
      const btDeviceCtor = (globalThis as { BluetoothDevice?: { prototype?: object } })
        .BluetoothDevice;
      const supportsWatchAdv =
        typeof btDeviceCtor !== 'undefined' &&
        Boolean(btDeviceCtor.prototype && 'watchAdvertisements' in btDeviceCtor.prototype);

      const optionalServices = [GAN_GEN4_SERVICE, GAN_GEN3_SERVICE, GAN_GEN2_SERVICE];
      const baseOptions: RequestDeviceOptions = options?.acceptAllDevices
        ? {
            acceptAllDevices: true,
            optionalServices,
          }
        : {
            filters: [
              { namePrefix: 'GAN' },
              { namePrefix: 'Gan' },
              { namePrefix: 'MG' },
              { namePrefix: 'AiCube' },
              { services: [GAN_GEN4_SERVICE] },
              { services: [GAN_GEN3_SERVICE] },
              { services: [GAN_GEN2_SERVICE] },
            ],
            optionalServices,
          };

      if (supportsWatchAdv) {
        baseOptions.optionalManufacturerData = GAN_CIC_LIST;
      }

      // IMPORTANT: Call requestDevice() BEFORE any async await to preserve user-gesture activation!
      const device = await navigator.bluetooth.requestDevice(baseOptions);

      await ensureCubeWasm();

      const devName = device.name || 'GAN Cube';
      this.log(`選択されました: ${devName}`);

      // 1. Check saved MAC, then try watchAdvertisements(), then fallback to manual prompt
      const saved = loadSavedMacs()[device.id] || '';
      let mac: string | null = saved || null;
      if (!mac) {
        this.log('BLE広告パケットから MAC アドレスを自動取得中...');
        mac = await this.tryAutoExtractMac(device);
      }
      if (!mac) {
        this.log('MACアドレスの自動取得がブラウザで制限されているため手動入力を要求します');
        mac = await promptForMac(devName, saved);
      }
      if (!mac) {
        this.update({ connecting: false, error: 'MACアドレスが入力されなかったためキャンセルしました。' });
        return;
      }

      const normalizedMac = this.normalizeMac(mac);
      if (!normalizedMac) {
        this.update({
          connecting: false,
          error: 'MACアドレスの形式が正しくありません（例: AA:BB:CC:DD:EE:FF）。',
        });
        return;
      }
      mac = normalizedMac;
      saveMacForDevice(device.id, mac);

      this.log(`GATT 接続中... (MAC: ${mac})`);
      const server = await device.gatt!.connect();

      let generation: 'Gen4' | 'Gen3' | 'Gen2' | null = null;
      let cmdChar: BluetoothRemoteGATTCharacteristic | null = null;
      let stateChar: BluetoothRemoteGATTCharacteristic | null = null;

      let services: BluetoothRemoteGATTService[] = [];
      try {
        services = await server.getPrimaryServices();
      } catch {
        // Fallback: probe each GAN service UUID individually
        for (const svcUuid of optionalServices) {
          try {
            services.push(await server.getPrimaryService(svcUuid));
            break;
          } catch {
            // Try next generation
          }
        }
      }

      for (const service of services) {
        const uuid = service.uuid.toLowerCase();
        if (uuid === GAN_GEN4_SERVICE) {
          generation = 'Gen4';
          cmdChar = await service.getCharacteristic(GAN_GEN4_CMD);
          stateChar = await service.getCharacteristic(GAN_GEN4_STATE);
          break;
        } else if (uuid === GAN_GEN3_SERVICE) {
          generation = 'Gen3';
          cmdChar = await service.getCharacteristic(GAN_GEN3_CMD);
          stateChar = await service.getCharacteristic(GAN_GEN3_STATE);
          break;
        } else if (uuid === GAN_GEN2_SERVICE) {
          generation = 'Gen2';
          cmdChar = await service.getCharacteristic(GAN_GEN2_CMD);
          stateChar = await service.getCharacteristic(GAN_GEN2_STATE);
          break;
        }
      }

      if (!generation || !cmdChar || !stateChar) {
        throw new Error('対応する GAN サービス (Gen4/Gen3/Gen2) が見つかりませんでした。選択したデバイスが GAN スマートキューブか確認してください。');
      }

      const isMoYu = devName.startsWith('AiCube');
      this.detachPreviousSession();
      this.wasmSession = new WasmGanSession(mac, generation.toLowerCase(), isMoYu);
      this.device = device;
      this.cmdChar = cmdChar;
      this.stateChar = stateChar;
      this.unrecognizedCount = 0;

      device.addEventListener('gattserverdisconnected', this.onDisconnected);
      stateChar.addEventListener('characteristicvaluechanged', this.onStateNotification);
      await stateChar.startNotifications();

      this.update({
        connected: true,
        connecting: false,
        deviceName: devName,
        macAddress: mac,
        generation,
        error: null,
      });
      this.log(`接続完了！プロトコル: GAN ${generation} (Rust WASM 復号)`);

      this.sendCommand('REQUEST_FACELETS');
      this.sendCommand('REQUEST_HARDWARE');
      this.sendCommand('REQUEST_BATTERY');

      if (this.keepAliveTimer !== null) clearInterval(this.keepAliveTimer);
      this.keepAliveTimer = window.setInterval(() => {
        if (this.snapshot.connected) {
          this.sendCommand('REQUEST_BATTERY');
        }
      }, 25_000);
    } catch (err) {
      const msg = this.formatConnectionError(err);
      this.update({ connecting: false, error: msg });
      this.log(`接続エラー: ${msg}`);
    }
  }

  clearError() {
    if (this.snapshot.error) {
      this.update({ error: null });
    }
  }

  async editSavedMac(newMac: string) {
    const normalized = this.normalizeMac(newMac);
    if (!normalized) {
      this.update({ error: 'MACアドレスの形式が正しくありません（例: AA:BB:CC:DD:EE:FF）。' });
      return;
    }
    if (!this.device || !this.snapshot.generation) return;

    saveMacForDevice(this.device.id, normalized);
    const devName = this.device.name || this.snapshot.deviceName || 'GAN Cube';
    const isMoYu = devName.startsWith('AiCube');
    this.wasmSession?.free();
    this.wasmSession = new WasmGanSession(
      normalized,
      this.snapshot.generation.toLowerCase(),
      isMoYu,
    );
    this.unrecognizedCount = 0;
    this.update({ macAddress: normalized, error: null });
    this.log(`MACアドレスを ${normalized} に切り替えました。盤面を再同期中...`);
    this.sendCommand('REQUEST_FACELETS');
    this.sendCommand('REQUEST_HARDWARE');
    this.sendCommand('REQUEST_BATTERY');
  }

  clearSavedMacs() {
    localStorage.removeItem(SAVED_MACS_KEY);
    this.log('保存済み MAC アドレスをすべて削除しました。');
  }

  disconnect() {
    if (this.keepAliveTimer !== null) {
      clearInterval(this.keepAliveTimer);
      this.keepAliveTimer = null;
    }
    this.writeQueue = [];
    this.isDraining = false;

    if (this.stateChar) {
      this.stateChar.removeEventListener('characteristicvaluechanged', this.onStateNotification);
      this.stateChar.stopNotifications().catch(() => {});
    }
    if (this.device) {
      this.device.removeEventListener('gattserverdisconnected', this.onDisconnected);
      if (this.device.gatt?.connected) {
        this.device.gatt.disconnect();
      }
    }
    this.cleanupAfterDisconnect();
    this.log('切断しました');
  }

  sendCommand(cmd: 'REQUEST_FACELETS' | 'REQUEST_HARDWARE' | 'REQUEST_BATTERY' | 'REQUEST_RESET') {
    if (!this.wasmSession) return;
    try {
      const encrypted = this.wasmSession.encrypt_command(cmd);
      this.enqueueWrite(encrypted);
    } catch (e) {
      this.log(`コマンド暗号化失敗: ${String(e)}`);
    }
  }

  private enqueueWrite(bytes: Uint8Array) {
    if (this.writeQueue.length >= 8) {
      this.writeQueue.shift();
    }
    this.writeQueue.push(bytes);
    void this.drainWrites();
  }

  private async drainWrites() {
    if (this.isDraining) return;
    this.isDraining = true;
    while (this.writeQueue.length > 0 && this.cmdChar && this.device?.gatt?.connected) {
      const payload = this.writeQueue.shift()!;
      try {
        const buffer = payload.slice().buffer;
        if (this.cmdChar.properties.writeWithoutResponse && typeof this.cmdChar.writeValueWithoutResponse === 'function') {
          await this.cmdChar.writeValueWithoutResponse(buffer);
        } else {
          await this.cmdChar.writeValue(buffer);
        }
      } catch (e) {
        this.log(`GATT送信警告: ${String(e)}`);
      }
      await new Promise((r) => setTimeout(r, 55));
    }
    this.isDraining = false;
  }

  private onStateNotification = (evt: Event) => {
    const ch = evt.target as BluetoothRemoteGATTCharacteristic;
    const val = ch.value;
    if (!val || val.byteLength < 16 || !this.wasmSession) return;

    const raw = new Uint8Array(val.buffer, val.byteOffset, val.byteLength);
    const ts = performance.now();

    try {
      // Zero-allocation fast path for 60Hz GYRO & unrecognized packets!
      const kind = this.wasmSession.decode_packet_fast(raw, ts);

      if (kind === 1) {
        this.unrecognizedCount = 0;
        if (this.snapshot.error?.includes('暗号復号に失敗')) {
          this.update({ error: null });
        }
        const q = this.latestGyro;
        q.x = this.wasmSession.gyro_x();
        q.y = this.wasmSession.gyro_y();
        q.z = this.wasmSession.gyro_z();
        q.w = this.wasmSession.gyro_w();
        if (!this.snapshot.gyroActive) {
          this.update({ gyroActive: true });
        }
        for (const gl of this.gyroListeners) gl(q);
        return;
      }

      if (kind === 0) {
        this.unrecognizedCount++;
        if (this.unrecognizedCount === 20) {
          const msg =
            '暗号復号に失敗しています（MACアドレスが一致していません）。macOS の chrome://bluetooth-internals は仮のアドレスを表示する場合があります。ネイティブ版 GAN Cube Studio や Cube Station で正しい MAC アドレスを確認し、「MAC変更」から入力してください。';
          this.update({ error: msg });
          this.log(`⚠️ ${msg}`);
        }
        return;
      }

      const res = this.wasmSession.take_decoded_result() as DecodeResult | null;
      if (!res) return;

      this.unrecognizedCount = 0;
      if (this.snapshot.error?.includes('暗号復号に失敗')) {
        this.update({ error: null });
      }

      for (const cmdBytes of res.outboundCommands) {
        this.enqueueWrite(new Uint8Array(cmdBytes));
      }

      for (const ev of res.events) {
        if (ev.type === 'GYRO') {
          const q = this.latestGyro;
          q.x = ev.x;
          q.y = ev.y;
          q.z = ev.z;
          q.w = ev.w;
          if (!this.snapshot.gyroActive) {
            this.update({ gyroActive: true });
          }
          for (const gl of this.gyroListeners) gl(q);
          continue;
        }
        if (ev.type === 'BATTERY') {
          if (this.snapshot.batteryLevel !== ev.level) {
            this.update({ batteryLevel: ev.level });
          }
        } else if (ev.type === 'HARDWARE') {
          this.update({
            hardwareInfo: {
              hardwareName: ev.hardwareName,
              hardwareVersion: ev.hardwareVersion,
              softwareVersion: ev.softwareVersion,
              productDate: ev.productDate,
              gyroSupported: ev.gyroSupported,
            },
          });
          this.log(`HW: ${ev.hardwareName} (FW ${ev.softwareVersion} / HW ${ev.hardwareVersion})`);
        }
        for (const el of this.eventListeners) el(ev);
      }
    } catch (e) {
      this.log(`復号エラー: ${String(e)}`);
    }
  };

  private onDisconnected = () => {
    this.log('キューブとの接続が終了しました');
    for (const el of this.eventListeners) {
      el({ type: 'DISCONNECT', timestampMs: performance.now() });
    }
    this.cleanupAfterDisconnect();
  };

  private detachPreviousSession() {
    if (this.keepAliveTimer !== null) {
      clearInterval(this.keepAliveTimer);
      this.keepAliveTimer = null;
    }
    this.writeQueue = [];
    this.isDraining = false;
    if (this.stateChar) {
      this.stateChar.removeEventListener('characteristicvaluechanged', this.onStateNotification);
    }
    if (this.device) {
      this.device.removeEventListener('gattserverdisconnected', this.onDisconnected);
    }
    this.wasmSession?.free();
    this.wasmSession = null;
    this.cmdChar = null;
    this.stateChar = null;
    this.device = null;
  }

  private cleanupAfterDisconnect() {
    this.detachPreviousSession();
    this.update({
      connected: false,
      connecting: false,
      deviceName: null,
      generation: null,
      batteryLevel: null,
      hardwareInfo: null,
      gyroActive: false,
    });
  }
}

export const ganBluetooth = new GanWebBluetoothDriver();
