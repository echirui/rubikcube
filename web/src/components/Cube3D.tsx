import { useEffect, useRef } from 'react';
import * as THREE from 'three';
import {
  ganBluetooth,
  type CubeMoveAnimation,
  type GanQuaternion,
} from '../bluetooth/ganWebBluetooth';
import { GAN_FACE_COLOR_HEX, type FaceSymbol } from '../wasm/cubeEngine';

export type { CubeMoveAnimation };

interface Cube3DProps {
  facelets: string;
  lastAnimatedMove?: CubeMoveAnimation | null;
  gyroEnabled: boolean;
  calibrationTrigger: number;
  height?: number;
}

interface CubieRecord {
  gx: number;
  gy: number;
  gz: number;
  group: THREE.Group;
  stickers: Partial<Record<FaceSymbol, THREE.Mesh>>;
}

function toThreeQuat(q: GanQuaternion): THREE.Quaternion {
  // GAN frame: +X Red, +Y Blue, +Z White -> Three.js: +X Red, +Y White, +Z Green (-Z Blue)
  const quat = new THREE.Quaternion(q.x, q.z, -q.y, q.w);
  if (quat.lengthSq() < 1e-6) return new THREE.Quaternion();
  return quat.normalize();
}

export function Cube3D({
  facelets,
  lastAnimatedMove,
  gyroEnabled,
  calibrationTrigger,
  height = 310,
}: Cube3DProps) {
  const containerRef = useRef<HTMLDivElement | null>(null);

  const stateRef = useRef({
    facelets,
    gyroEnabled,
    lastMoveId: -1,
    lastCalib: calibrationTrigger,
    homeOffset: new THREE.Quaternion(),
    currentQuat: new THREE.Quaternion(),
    targetGyro: new THREE.Quaternion(),
    userOrbitEuler: new THREE.Euler(0, 0, 0, 'YXZ'),
    isDragging: false,
    dragLast: { x: 0, y: 0 },
  });

  stateRef.current.facelets = facelets;
  stateRef.current.gyroEnabled = gyroEnabled;

  const animRef = useRef<{
    pivot: THREE.Group | null;
    axis: THREE.Vector3;
    targetAngle: number;
    startTime: number;
    duration: number;
    affected: CubieRecord[];
    afterFacelets: string;
  } | null>(null);

  const sceneObjsRef = useRef<{
    cubeRoot: THREE.Group;
    cubies: CubieRecord[];
    applyColors: (f: string) => void;
    finishAnim: () => void;
    startAnim: (anim: CubeMoveAnimation) => void;
  } | null>(null);

  // Calibrate gyro when trigger increments
  useEffect(() => {
    if (calibrationTrigger !== stateRef.current.lastCalib) {
      stateRef.current.lastCalib = calibrationTrigger;
      const cur = toThreeQuat(ganBluetooth.latestGyro);
      stateRef.current.homeOffset.copy(cur).invert();
    }
  }, [calibrationTrigger]);

  // Trigger move animation or color snap when props change
  useEffect(() => {
    const objs = sceneObjsRef.current;
    if (!objs) return;
    if (lastAnimatedMove && lastAnimatedMove.id !== stateRef.current.lastMoveId) {
      stateRef.current.lastMoveId = lastAnimatedMove.id;
      objs.startAnim(lastAnimatedMove);
    } else if (!animRef.current) {
      objs.applyColors(facelets);
    }
  }, [facelets, lastAnimatedMove]);

  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;

    const scene = new THREE.Scene();
    const width = container.clientWidth || 320;
    const camera = new THREE.PerspectiveCamera(36, width / height, 0.1, 100);
    camera.position.set(4.6, 3.8, 5.4);
    camera.lookAt(0, 0, 0);

    const renderer = new THREE.WebGLRenderer({
      antialias: true,
      alpha: true,
      powerPreference: 'high-performance',
    });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.setSize(width, height);
    renderer.domElement.style.display = 'block';
    renderer.domElement.style.width = '100%';
    renderer.domElement.style.height = '100%';
    container.innerHTML = '';
    container.appendChild(renderer.domElement);

    // 3-point studio lighting
    scene.add(new THREE.AmbientLight(0xffffff, 0.85));
    const keyLight = new THREE.DirectionalLight(0xffffff, 1.1);
    keyLight.position.set(6, 9, 8);
    scene.add(keyLight);
    const fillLight = new THREE.DirectionalLight(0xdbeafe, 0.55);
    fillLight.position.set(-7, -3, 6);
    scene.add(fillLight);
    const rimLight = new THREE.DirectionalLight(0xffffff, 0.45);
    rimLight.position.set(0, 5, -9);
    scene.add(rimLight);

    const cubeRoot = new THREE.Group();
    scene.add(cubeRoot);

    const spacing = 1.02;
    const bodyGeo = new THREE.BoxGeometry(0.95, 0.95, 0.95);
    const bodyMat = new THREE.MeshStandardMaterial({
      color: 0x151820,
      roughness: 0.35,
      metalness: 0.15,
    });
    const stickerGeo = new THREE.PlaneGeometry(0.83, 0.83);
    const offset = 0.481;

    // Share 6 pooled MeshStandardMaterial instances (1 per face color) instead of 54 individual materials
    const sharedStickerMats: Record<FaceSymbol, THREE.MeshStandardMaterial> = {
      U: new THREE.MeshStandardMaterial({ color: GAN_FACE_COLOR_HEX.U, roughness: 0.24, metalness: 0.04 }),
      R: new THREE.MeshStandardMaterial({ color: GAN_FACE_COLOR_HEX.R, roughness: 0.24, metalness: 0.04 }),
      F: new THREE.MeshStandardMaterial({ color: GAN_FACE_COLOR_HEX.F, roughness: 0.24, metalness: 0.04 }),
      D: new THREE.MeshStandardMaterial({ color: GAN_FACE_COLOR_HEX.D, roughness: 0.24, metalness: 0.04 }),
      L: new THREE.MeshStandardMaterial({ color: GAN_FACE_COLOR_HEX.L, roughness: 0.24, metalness: 0.04 }),
      B: new THREE.MeshStandardMaterial({ color: GAN_FACE_COLOR_HEX.B, roughness: 0.24, metalness: 0.04 }),
    };

    const cubies: CubieRecord[] = [];
    for (let gx = -1; gx <= 1; gx++) {
      for (let gy = -1; gy <= 1; gy++) {
        for (let gz = -1; gz <= 1; gz++) {
          const group = new THREE.Group();
          group.position.set(gx * spacing, gy * spacing, gz * spacing);
          group.add(new THREE.Mesh(bodyGeo, bodyMat));

          const stickers: Partial<Record<FaceSymbol, THREE.Mesh>> = {};
          const addSticker = (face: FaceSymbol, pos: [number, number, number], rot: [number, number, number]) => {
            const mesh = new THREE.Mesh(stickerGeo, sharedStickerMats[face]);
            mesh.position.set(...pos);
            mesh.rotation.set(...rot);
            group.add(mesh);
            stickers[face] = mesh;
          };

          if (gy === 1) addSticker('U', [0, offset, 0], [-Math.PI / 2, 0, 0]);
          if (gy === -1) addSticker('D', [0, -offset, 0], [Math.PI / 2, 0, 0]);
          if (gz === 1) addSticker('F', [0, 0, offset], [0, 0, 0]);
          if (gz === -1) addSticker('B', [0, 0, -offset], [0, Math.PI, 0]);
          if (gx === 1) addSticker('R', [offset, 0, 0], [0, Math.PI / 2, 0]);
          if (gx === -1) addSticker('L', [-offset, 0, 0], [0, -Math.PI / 2, 0]);

          cubeRoot.add(group);
          cubies.push({ gx, gy, gz, group, stickers });
        }
      }
    }

    const applyColors = (fStr: string) => {
      if (fStr.length !== 54) return;
      for (const c of cubies) {
        const setMat = (face: FaceSymbol, idx: number) => {
          const mesh = c.stickers[face];
          const ch = fStr[idx] as FaceSymbol;
          const targetMat = sharedStickerMats[ch];
          if (mesh && targetMat && mesh.material !== targetMat) {
            mesh.material = targetMat;
          }
        };
        if (c.stickers.U) setMat('U', 0 + (c.gz + 1) * 3 + (c.gx + 1));
        if (c.stickers.D) setMat('D', 27 + (1 - c.gz) * 3 + (c.gx + 1));
        if (c.stickers.F) setMat('F', 18 + (1 - c.gy) * 3 + (c.gx + 1));
        if (c.stickers.B) setMat('B', 45 + (1 - c.gy) * 3 + (1 - c.gx));
        if (c.stickers.R) setMat('R', 9 + (1 - c.gy) * 3 + (1 - c.gz));
        if (c.stickers.L) setMat('L', 36 + (1 - c.gy) * 3 + (c.gz + 1));
      }
    };

    const finishAnim = (overrideFacelets?: string) => {
      const anim = animRef.current;
      const targetColors = overrideFacelets ?? anim?.afterFacelets ?? stateRef.current.facelets;
      if (anim && anim.pivot) {
        for (const c of anim.affected) {
          anim.pivot.remove(c.group);
          cubeRoot.add(c.group);
          c.group.position.set(c.gx * spacing, c.gy * spacing, c.gz * spacing);
          c.group.rotation.set(0, 0, 0);
        }
        cubeRoot.remove(anim.pivot);
      }
      animRef.current = null;
      applyColors(targetColors);
    };

    const startAnim = (req: CubeMoveAnimation) => {
      // Snap any prior animation, then paint exact PRE-move colors before rotating!
      finishAnim(req.beforeFacelets);
      const face = req.move[0] as FaceSymbol;
      const suf = req.move.slice(1);
      const dirSign = suf === "'" ? 1 : suf === '2' ? -2 : -1;
      const angle = dirSign * (Math.PI / 2);

      let axis = new THREE.Vector3(0, 1, 0);
      let affected: CubieRecord[] = [];
      switch (face) {
        case 'U': axis = new THREE.Vector3(0, 1, 0); affected = cubies.filter((c) => c.gy === 1); break;
        case 'D': axis = new THREE.Vector3(0, -1, 0); affected = cubies.filter((c) => c.gy === -1); break;
        case 'R': axis = new THREE.Vector3(1, 0, 0); affected = cubies.filter((c) => c.gx === 1); break;
        case 'L': axis = new THREE.Vector3(-1, 0, 0); affected = cubies.filter((c) => c.gx === -1); break;
        case 'F': axis = new THREE.Vector3(0, 0, 1); affected = cubies.filter((c) => c.gz === 1); break;
        case 'B': axis = new THREE.Vector3(0, 0, -1); affected = cubies.filter((c) => c.gz === -1); break;
      }

      const pivot = new THREE.Group();
      cubeRoot.add(pivot);
      for (const c of affected) {
        cubeRoot.remove(c.group);
        pivot.add(c.group);
      }
      animRef.current = {
        pivot,
        axis,
        targetAngle: angle,
        startTime: performance.now(),
        duration: 55,
        affected,
        afterFacelets: req.afterFacelets,
      };
    };

    sceneObjsRef.current = { cubeRoot, cubies, applyColors, finishAnim, startAnim };
    applyColors(stateRef.current.facelets);

    // Direct 60Hz gyro stream subscription (zero React re-renders!)
    const unsubGyro = ganBluetooth.subscribeGyro((q) => {
      stateRef.current.targetGyro.copy(toThreeQuat(q));
    });

    // Direct BLE -> Three.js move animation bus (bypasses React reconciliation latency!)
    const unsubMoveAnim = ganBluetooth.subscribeMoveAnimation((req) => {
      if (req.id !== stateRef.current.lastMoveId) {
        stateRef.current.lastMoveId = req.id;
        stateRef.current.facelets = req.afterFacelets;
        startAnim(req);
      }
    });

    // Pointer orbit when gyro is off
    const dom = renderer.domElement;
    const onPointerDown = (e: PointerEvent) => {
      if (stateRef.current.gyroEnabled) return;
      stateRef.current.isDragging = true;
      stateRef.current.dragLast = { x: e.clientX, y: e.clientY };
      dom.setPointerCapture(e.pointerId);
    };
    const onPointerMove = (e: PointerEvent) => {
      if (!stateRef.current.isDragging || stateRef.current.gyroEnabled) return;
      const dx = e.clientX - stateRef.current.dragLast.x;
      const dy = e.clientY - stateRef.current.dragLast.y;
      stateRef.current.dragLast = { x: e.clientX, y: e.clientY };
      stateRef.current.userOrbitEuler.y += dx * 0.008;
      stateRef.current.userOrbitEuler.x = Math.max(-1.2, Math.min(1.2, stateRef.current.userOrbitEuler.x + dy * 0.008));
    };
    const onPointerUp = () => {
      stateRef.current.isDragging = false;
    };
    dom.addEventListener('pointerdown', onPointerDown);
    dom.addEventListener('pointermove', onPointerMove);
    dom.addEventListener('pointerup', onPointerUp);
    dom.addEventListener('pointercancel', onPointerUp);

    const resizeObs = new ResizeObserver((entries) => {
      const w = entries[0]?.contentRect.width || 320;
      camera.aspect = w / height;
      camera.updateProjectionMatrix();
      renderer.setSize(w, height);
    });
    resizeObs.observe(container);

    let rafId = 0;
    let paused = document.hidden;
    const targetQuat = new THREE.Quaternion();
    const renderLoop = (now: number) => {
      if (paused) {
        rafId = 0;
        return;
      }
      rafId = requestAnimationFrame(renderLoop);

      // Update face turn animation
      const anim = animRef.current;
      if (anim && anim.pivot) {
        const t = Math.min(1, (now - anim.startTime) / anim.duration);
        const eased = 1 - Math.pow(1 - t, 3);
        anim.pivot.setRotationFromAxisAngle(anim.axis, anim.targetAngle * eased);
        if (t >= 1) {
          finishAnim();
        }
      }

      // Update cubeRoot orientation smoothly (gyro or manual drag orbit)
      if (stateRef.current.gyroEnabled) {
        targetQuat.copy(stateRef.current.homeOffset).multiply(stateRef.current.targetGyro).normalize();
      } else {
        targetQuat.setFromEuler(stateRef.current.userOrbitEuler);
      }
      stateRef.current.currentQuat.slerp(targetQuat, 0.42);
      cubeRoot.quaternion.copy(stateRef.current.currentQuat);

      renderer.render(scene, camera);
    };

    const onVisibilityChange = () => {
      paused = document.hidden;
      if (!paused && rafId === 0) {
        rafId = requestAnimationFrame(renderLoop);
      }
    };
    document.addEventListener('visibilitychange', onVisibilityChange);
    if (!paused) {
      rafId = requestAnimationFrame(renderLoop);
    }

    return () => {
      paused = true;
      cancelAnimationFrame(rafId);
      document.removeEventListener('visibilitychange', onVisibilityChange);
      unsubGyro();
      unsubMoveAnim();
      resizeObs.disconnect();
      dom.removeEventListener('pointerdown', onPointerDown);
      dom.removeEventListener('pointermove', onPointerMove);
      dom.removeEventListener('pointerup', onPointerUp);
      dom.removeEventListener('pointercancel', onPointerUp);
      bodyGeo.dispose();
      bodyMat.dispose();
      stickerGeo.dispose();
      for (const mat of Object.values(sharedStickerMats)) {
        mat.dispose();
      }
      renderer.dispose();
    };
  }, [height]);

  return (
    <div
      ref={containerRef}
      style={{
        inlineSize: '100%',
        blockSize: `${height}px`,
        cursor: gyroEnabled ? 'default' : 'grab',
        touchAction: 'none',
      }}
      aria-label="3D Rubik's Cube"
    />
  );
}
