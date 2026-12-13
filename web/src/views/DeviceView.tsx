import { useEffect, useState } from 'react';
import { Battery, Bluetooth, CheckCircle2, Crosshair, RefreshCw, Terminal } from 'lucide-react';
import { ganBluetooth, type BluetoothSnapshot, type GanQuaternion } from '../bluetooth/ganWebBluetooth';
import { VirtualMovePad } from '../components/SharedWidgets';

interface DeviceViewProps {
  bt: BluetoothSnapshot;
  onConnect: () => void;
  onConnectAllDevices: () => void;
  onDisconnect: () => void;
  onEditMac: () => void;
  onSyncFacelets: () => void;
  onResetSolved: () => void;
  onCalibrateGyro: () => void;
  onVirtualMove: (mv: string) => void;
}

export function DeviceView(props: DeviceViewProps) {
  const {
    bt,
    onConnect,
    onConnectAllDevices,
    onDisconnect,
    onEditMac,
    onSyncFacelets,
    onResetSolved,
    onCalibrateGyro,
    onVirtualMove,
  } = props;

  // Throttled 4Hz gyro readout ONLY while DeviceView is mounted
  const [debugGyro, setDebugGyro] = useState<GanQuaternion>(ganBluetooth.latestGyro);
  useEffect(() => {
    let last = 0;
    return ganBluetooth.subscribeGyro((q) => {
      const now = performance.now();
      if (now - last >= 250) {
        last = now;
        setDebugGyro(q);
      }
    });
  }, []);

  return (
    <div className="page-stack">
      <h2 style={{ margin: 0, fontSize: 20 }}>デバイス設定（GAN i4 Maglev / Web Bluetooth）</h2>

      <section className="card" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
        <div className="row-between">
          <div className="row" style={{ gap: 12 }}>
            <div
              style={{
                inlineSize: 46,
                blockSize: 46,
                borderRadius: 12,
                display: 'grid',
                placeItems: 'center',
                background: bt.connected ? 'rgba(34,197,94,0.16)' : 'rgba(59,130,246,0.16)',
                color: bt.connected ? '#22c55e' : '#3b82f6',
              }}
            >
              <Bluetooth size={24} />
            </div>
            <div>
              <strong style={{ fontSize: 15 }}>
                {bt.connected
                  ? `接続済み: ${bt.deviceName}`
                  : bt.connecting
                    ? '接続中...'
                    : 'キューブ未接続'}
              </strong>
              <div className="muted" style={{ fontSize: 12 }}>
                GAN Gen4（GAN i4 Maglev 等）・Gen3・Gen2 自動判別 / Rust WASM AES-128-CBC 暗号復号
              </div>
            </div>
          </div>

          <div className="row">
            {bt.connected ? (
              <>
                <button type="button" className="btn" onClick={onEditMac}>
                  MAC変更
                </button>
                <button type="button" className="btn btn-danger" onClick={onDisconnect}>
                  切断
                </button>
              </>
            ) : (
              <>
                <button
                  type="button"
                  className="btn btn-primary"
                  disabled={bt.connecting || !bt.supported}
                  onClick={onConnect}
                >
                  <Bluetooth size={15} /> {bt.connecting ? '接続中...' : 'GAN キューブに接続'}
                </button>
                <button
                  type="button"
                  className="btn"
                  disabled={bt.connecting || !bt.supported}
                  onClick={onConnectAllDevices}
                  title="フィルターで見つからない場合、周囲のすべてのBLEデバイスから選択します"
                >
                  全BLEデバイスから選択
                </button>
                <button
                  type="button"
                  className="btn"
                  disabled={bt.connecting}
                  onClick={() => ganBluetooth.clearSavedMacs()}
                  title="誤って保存したMACアドレスを消去します"
                >
                  保存MAC削除
                </button>
              </>
            )}
          </div>
        </div>

        {!bt.supported && (
          <div style={{ padding: 10, borderRadius: 9, background: 'rgba(239,68,68,0.16)', color: '#f87171', fontSize: 13 }}>
            このブラウザは Web Bluetooth API に対応していません。Mac/PC は <strong>Google Chrome / Edge</strong>、iPad/iPhone は App Store の{' '}
            <strong>Bluefy ブラウザ</strong> から開いてください（仮想キューブはどのブラウザでもテストできます）。
          </div>
        )}

        {bt.error && (
          <div
            style={{
              padding: 10,
              borderRadius: 9,
              background: 'rgba(239,68,68,0.16)',
              color: '#f87171',
              fontSize: 13,
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              gap: 10,
            }}
          >
            <span>{bt.error}</span>
            {bt.connected && (
              <button type="button" className="btn btn-sm btn-primary" onClick={onEditMac} style={{ flexShrink: 0 }}>
                MAC変更
              </button>
            )}
          </div>
        )}

        <div className="muted" style={{ fontSize: 12, lineHeight: 1.6 }}>
          <div>
            <strong>接続できないときのチェックリスト:</strong>
          </div>
          <div>
            1. <strong>Google Chrome / Edge で開く</strong>: エディタ内蔵ブラウザや Safari では Web Bluetooth の選択画面が開けません。<code className="mono">http://localhost:5173/</code> を Chrome で直接開いてください。
          </div>
          <div>
            2. <strong>キューブを1回回す</strong>: GAN i4 Maglev のスリープを解除してください。
          </div>
          <div>
            3. <strong>他アプリの接続を切る</strong>: ネイティブ版 GAN Cube Studio やスマホの Cube Station が接続中だと BLE が占有されて見つかりません。
          </div>
          <div>
            4. <strong>macOS の Bluetooth 権限</strong>: 「システム設定 → プライバシーとセキュリティ → Bluetooth」で Google Chrome がオンになっているか確認してください。
          </div>
        </div>
      </section>

      {bt.connected && (
        <section className="card" style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
          <div className="row-between">
            <div className="row">
              <strong>接続デバイス情報</strong>
              {bt.generation && (
                <span className="pill" style={{ background: 'rgba(59,130,246,0.2)', color: '#60a5fa' }}>
                  GAN {bt.generation}
                </span>
              )}
            </div>
            {bt.batteryLevel !== null && (
              <span className="row mono" style={{ fontSize: 14, fontWeight: 700, color: bt.batteryLevel > 20 ? '#22c55e' : '#ef4444' }}>
                <Battery size={16} /> {bt.batteryLevel}%
              </span>
            )}
          </div>

          <div className="kpi-grid">
            <div className="kpi-card">
              <span className="muted" style={{ fontSize: 11 }}>デバイス名</span>
              <strong className="mono">{bt.deviceName || '—'}</strong>
            </div>
            <div className="kpi-card">
              <span className="muted" style={{ fontSize: 11 }}>MACアドレス</span>
              <strong className="mono">{bt.macAddress || '—'}</strong>
            </div>
            <div className="kpi-card">
              <span className="muted" style={{ fontSize: 11 }}>モデルID</span>
              <strong className="mono">{bt.hardwareInfo?.hardwareName || '取得中...'}</strong>
            </div>
            <div className="kpi-card">
              <span className="muted" style={{ fontSize: 11 }}>FW / HW</span>
              <strong className="mono">
                {bt.hardwareInfo ? `${bt.hardwareInfo.softwareVersion} / ${bt.hardwareInfo.hardwareVersion}` : '—'}
              </strong>
            </div>
            <div className="kpi-card">
              <span className="muted" style={{ fontSize: 11 }}>ジャイロ</span>
              <strong style={{ color: bt.gyroActive ? '#22c55e' : 'var(--text-muted)' }}>
                {bt.gyroActive ? 'アクティブ (60Hz)' : '待機中'}
              </strong>
            </div>
          </div>

          <div className="row-between" style={{ fontSize: 12.5 }}>
            <span className="mono muted">
              四元数: w:{debugGyro.w.toFixed(2)} x:{debugGyro.x.toFixed(2)} y:{debugGyro.y.toFixed(2)} z:{debugGyro.z.toFixed(2)}
            </span>
            <button type="button" className="btn btn-sm" onClick={onCalibrateGyro}>
              <Crosshair size={13} /> 正面キャリブレーション
            </button>
          </div>

          <div className="row">
            <button type="button" className="btn" onClick={onSyncFacelets}>
              <RefreshCw size={14} /> 盤面状態を再同期
            </button>
            <button type="button" className="btn" onClick={onResetSolved}>
              <CheckCircle2 size={14} /> キューブ内部を完成状態にリセット
            </button>
          </div>
        </section>
      )}

      <VirtualMovePad
        onMove={onVirtualMove}
        title="仮想キューブ・デバッグ操作（物理キューブ未接続時でも全機能をテスト可能）"
      />

      <section className="card" style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
        <div className="row" style={{ gap: 7 }}>
          <Terminal size={16} />
          <strong>Bluetooth 通信ログ</strong>
        </div>
        <div className="log-box">
          {bt.logs.length === 0 ? (
            <span>ログはまだありません</span>
          ) : (
            bt.logs.map((line, i) => <div key={i}>{line}</div>)
          )}
        </div>
      </section>
    </div>
  );
}
