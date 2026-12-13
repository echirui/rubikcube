import SwiftUI
import SceneKit
import Combine
import simd
#if os(macOS)
import AppKit
private typealias PlatformColor = NSColor
private typealias SCNCoord = CGFloat
#else
import UIKit
private typealias PlatformColor = UIColor
private typealias SCNCoord = Float
#endif

/// Interactive 3D SceneKit view of the 3x3 Rubik's Cube with smooth move animations and GAN gyro tracking.
/// Supports both macOS (NSViewRepresentable) and iPadOS/iOS (UIViewRepresentable).
public struct CubeSceneView {
    public let cubeState: CubeState
    public let lastAnimatedMove: (move: CubeMove, id: UUID)?
    public let gyroStream: CurrentValueSubject<GanQuaternion, Never>
    public let gyroEnabled: Bool
    public let calibrationTrigger: UUID
    public let whiteOnBottom: Bool

    public init(
        cubeState: CubeState,
        lastAnimatedMove: (move: CubeMove, id: UUID)?,
        gyroStream: CurrentValueSubject<GanQuaternion, Never>,
        gyroEnabled: Bool,
        calibrationTrigger: UUID,
        whiteOnBottom: Bool = false
    ) {
        self.cubeState = cubeState
        self.lastAnimatedMove = lastAnimatedMove
        self.gyroStream = gyroStream
        self.gyroEnabled = gyroEnabled
        self.calibrationTrigger = calibrationTrigger
        self.whiteOnBottom = whiteOnBottom
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    private func buildSCNView(coordinator: Coordinator) -> SCNView {
        let scnView = SCNView()
        scnView.backgroundColor = .clear
        #if os(iOS)
        scnView.isOpaque = false
        #endif
        scnView.antialiasingMode = .multisampling4X
        scnView.allowsCameraControl = !gyroEnabled
        scnView.autoenablesDefaultLighting = false
        scnView.preferredFramesPerSecond = 60

        let scene = SCNScene()
        scnView.scene = scene

        // Studio Camera
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 36
        cameraNode.position = SCNVector3(SCNCoord(4.6), SCNCoord(3.8), SCNCoord(5.4))
        cameraNode.look(at: SCNVector3(SCNCoord(0), SCNCoord(0), SCNCoord(0)))
        scene.rootNode.addChildNode(cameraNode)
        coordinator.cameraNode = cameraNode

        // 3-Point Studio Lighting
        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .omni
        keyLight.light?.intensity = 950
        keyLight.position = SCNVector3(SCNCoord(6), SCNCoord(9), SCNCoord(8))
        scene.rootNode.addChildNode(keyLight)

        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .omni
        fillLight.light?.intensity = 520
        fillLight.position = SCNVector3(SCNCoord(-7), SCNCoord(-3), SCNCoord(6))
        scene.rootNode.addChildNode(fillLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .omni
        rimLight.light?.intensity = 420
        rimLight.position = SCNVector3(SCNCoord(0), SCNCoord(5), SCNCoord(-9))
        scene.rootNode.addChildNode(rimLight)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 420
        ambient.light?.color = PlatformColor(white: 0.92, alpha: 1.0)
        scene.rootNode.addChildNode(ambient)

        // Cube Root (receives gyro orientation)
        let cubeRoot = SCNNode()
        scene.rootNode.addChildNode(cubeRoot)
        coordinator.cubeRoot = cubeRoot

        coordinator.buildCubies(in: cubeRoot)
        coordinator.applyColors(from: cubeState)
        coordinator.lastCalibrationTrigger = calibrationTrigger
        coordinator.setInitialOrientation(whiteOnBottom: whiteOnBottom)
        coordinator.bindGyroStream(gyroStream, enabled: gyroEnabled, whiteOnBottom: whiteOnBottom)

        return scnView
    }

    private func updateSCNView(_ scnView: SCNView, coordinator: Coordinator) {
        scnView.allowsCameraControl = !gyroEnabled
        coordinator.gyroEnabled = gyroEnabled
        coordinator.whiteOnBottom = whiteOnBottom

        if coordinator.lastCalibrationTrigger != calibrationTrigger {
            coordinator.lastCalibrationTrigger = calibrationTrigger
            coordinator.calibrate(currentGanQuat: gyroStream.value, whiteOnBottom: whiteOnBottom)
        }

        coordinator.updateGyro(ganQuat: gyroStream.value, enabled: gyroEnabled, whiteOnBottom: whiteOnBottom)

        if let anim = lastAnimatedMove, anim.id != coordinator.lastMoveId {
            coordinator.lastMoveId = anim.id
            coordinator.animateMove(anim.move, targetState: cubeState)
        } else if !coordinator.isAnimating {
            coordinator.applyColors(from: cubeState)
        }
    }

    // MARK: - Coordinator

    public final class Coordinator {
        struct CubieRecord {
            let gx: Int
            let gy: Int
            let gz: Int
            let node: SCNNode
            let stickers: [CubeFace: SCNMaterial]
        }

        var cameraNode: SCNNode?
        var cubeRoot: SCNNode?
        var cubies: [CubieRecord] = []
        var lastMoveId: UUID?
        var lastCalibrationTrigger: UUID = UUID()
        var isAnimating: Bool = false
        var gyroEnabled: Bool = false
        var whiteOnBottom: Bool = false
        private var gyroCancellable: AnyCancellable?

        func bindGyroStream(_ stream: CurrentValueSubject<GanQuaternion, Never>, enabled: Bool, whiteOnBottom: Bool) {
            self.gyroEnabled = enabled
            self.whiteOnBottom = whiteOnBottom
            gyroCancellable?.cancel()
            gyroCancellable = stream.sink { [weak self] quat in
                guard let self else { return }
                self.updateGyro(ganQuat: quat, enabled: self.gyroEnabled, whiteOnBottom: self.whiteOnBottom)
            }
        }

        private static let z2Quat = simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 0, 1))
        private var homeOffsetQuat = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        private var hasCalibrated: Bool = false
        private var currentDisplayQuat = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        private var latestTargetState: CubeState = .solved
        private var activePivot: SCNNode?

        private let spacing: Double = 1.02
        private let bodySize: CGFloat = 0.96
        private let stickerSize: CGFloat = 0.84
        private let stickerThickness: CGFloat = 0.03

        func buildCubies(in root: SCNNode) {
            cubies.removeAll()

            let bodyMaterial = SCNMaterial()
            bodyMaterial.diffuse.contents = PlatformColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
            bodyMaterial.roughness.contents = 0.35
            bodyMaterial.metalness.contents = 0.15

            for gx in -1...1 {
                for gy in -1...1 {
                    for gz in -1...1 {
                        let cubieNode = SCNNode()
                        cubieNode.position = SCNVector3(
                            SCNCoord(Double(gx) * spacing),
                            SCNCoord(Double(gy) * spacing),
                            SCNCoord(Double(gz) * spacing)
                        )

                        let box = SCNBox(width: bodySize, height: bodySize, length: bodySize, chamferRadius: 0.11)
                        box.materials = [bodyMaterial]
                        let bodyNode = SCNNode(geometry: box)
                        cubieNode.addChildNode(bodyNode)

                        var stickers: [CubeFace: SCNMaterial] = [:]

                        func addSticker(face: CubeFace, pos: SCNVector3, euler: SCNVector3) {
                            let plane = SCNBox(
                                width: stickerSize,
                                height: stickerSize,
                                length: stickerThickness,
                                chamferRadius: 0.06
                            )
                            let mat = SCNMaterial()
                            mat.lightingModel = .physicallyBased
                            mat.roughness.contents = 0.22
                            mat.metalness.contents = 0.04
                            plane.materials = [mat]
                            let stickerNode = SCNNode(geometry: plane)
                            stickerNode.position = pos
                            stickerNode.eulerAngles = euler
                            cubieNode.addChildNode(stickerNode)
                            stickers[face] = mat
                        }

                        let offset = SCNCoord(Double(bodySize) / 2.0 + 0.004)
                        let halfPi = SCNCoord(Double.pi / 2.0)
                        let piVal = SCNCoord(Double.pi)

                        if gy == 1 {
                            addSticker(face: .u, pos: SCNVector3(0, offset, 0), euler: SCNVector3(-halfPi, 0, 0))
                        }
                        if gy == -1 {
                            addSticker(face: .d, pos: SCNVector3(0, -offset, 0), euler: SCNVector3(halfPi, 0, 0))
                        }
                        if gz == 1 {
                            addSticker(face: .f, pos: SCNVector3(0, 0, offset), euler: SCNVector3(0, 0, 0))
                        }
                        if gz == -1 {
                            addSticker(face: .b, pos: SCNVector3(0, 0, -offset), euler: SCNVector3(0, piVal, 0))
                        }
                        if gx == 1 {
                            addSticker(face: .r, pos: SCNVector3(offset, 0, 0), euler: SCNVector3(0, halfPi, 0))
                        }
                        if gx == -1 {
                            addSticker(face: .l, pos: SCNVector3(-offset, 0, 0), euler: SCNVector3(0, -halfPi, 0))
                        }

                        root.addChildNode(cubieNode)
                        cubies.append(CubieRecord(gx: gx, gy: gy, gz: gz, node: cubieNode, stickers: stickers))
                    }
                }
            }
        }

        func applyColors(from state: CubeState) {
            latestTargetState = state
            for cubie in cubies {
                if let mat = cubie.stickers[.u] {
                    let row = cubie.gz + 1
                    let col = cubie.gx + 1
                    mat.diffuse.contents = color(for: state.facelets[0 + row * 3 + col])
                }
                if let mat = cubie.stickers[.d] {
                    let row = 1 - cubie.gz
                    let col = cubie.gx + 1
                    mat.diffuse.contents = color(for: state.facelets[27 + row * 3 + col])
                }
                if let mat = cubie.stickers[.f] {
                    let row = 1 - cubie.gy
                    let col = cubie.gx + 1
                    mat.diffuse.contents = color(for: state.facelets[18 + row * 3 + col])
                }
                if let mat = cubie.stickers[.b] {
                    let row = 1 - cubie.gy
                    let col = 1 - cubie.gx
                    mat.diffuse.contents = color(for: state.facelets[45 + row * 3 + col])
                }
                if let mat = cubie.stickers[.r] {
                    let row = 1 - cubie.gy
                    let col = 1 - cubie.gz
                    mat.diffuse.contents = color(for: state.facelets[9 + row * 3 + col])
                }
                if let mat = cubie.stickers[.l] {
                    let row = 1 - cubie.gy
                    let col = cubie.gz + 1
                    mat.diffuse.contents = color(for: state.facelets[36 + row * 3 + col])
                }
            }
        }

        func animateMove(_ move: CubeMove, targetState: CubeState) {
            latestTargetState = targetState
            guard let root = cubeRoot else { return }

            finishPendingAnimation(in: root)

            let (axis, angle, layerFilter) = rotationSpec(for: move)
            let affected = cubies.filter(layerFilter)

            let pivot = SCNNode()
            root.addChildNode(pivot)
            activePivot = pivot
            isAnimating = true

            for c in affected {
                c.node.removeFromParentNode()
                pivot.addChildNode(c.node)
            }

            let action = SCNAction.rotate(by: angle, around: axis, duration: 0.085)
            action.timingMode = .easeOut

            pivot.runAction(action) { [weak self] in
                DispatchQueue.main.async {
                    guard let self, let root = self.cubeRoot else { return }
                    if self.activePivot === pivot {
                        self.finishPendingAnimation(in: root)
                    }
                }
            }
        }

        private func finishPendingAnimation(in root: SCNNode) {
            if let pivot = activePivot {
                pivot.removeAllActions()
                for c in cubies {
                    if c.node.parent === pivot {
                        c.node.removeFromParentNode()
                        root.addChildNode(c.node)
                    }
                    c.node.eulerAngles = SCNVector3Zero
                    c.node.position = SCNVector3(
                        SCNCoord(Double(c.gx) * spacing),
                        SCNCoord(Double(c.gy) * spacing),
                        SCNCoord(Double(c.gz) * spacing)
                    )
                }
                pivot.removeFromParentNode()
                activePivot = nil
            }
            isAnimating = false
            applyColors(from: latestTargetState)
        }

        private func rotationSpec(for move: CubeMove) -> (SCNVector3, CGFloat, (CubieRecord) -> Bool) {
            let dirSign: CGFloat = {
                switch move.amount {
                case .cw: return -1.0
                case .ccw: return 1.0
                case .double: return -2.0
                }
            }()
            let quarter = CGFloat.pi / 2.0

            switch move.face {
            case .u:
                return (SCNVector3(0, 1, 0), dirSign * quarter, { $0.gy == 1 })
            case .d:
                return (SCNVector3(0, -1, 0), dirSign * quarter, { $0.gy == -1 })
            case .r:
                return (SCNVector3(1, 0, 0), dirSign * quarter, { $0.gx == 1 })
            case .l:
                return (SCNVector3(-1, 0, 0), dirSign * quarter, { $0.gx == -1 })
            case .f:
                return (SCNVector3(0, 0, 1), dirSign * quarter, { $0.gz == 1 })
            case .b:
                return (SCNVector3(0, 0, -1), dirSign * quarter, { $0.gz == -1 })
            }
        }

        private func toSceneKitQuat(_ q: GanQuaternion) -> simd_quatf {
            // GAN coordinate system: +X Red, +Y Blue, +Z White
            // SceneKit system: +X Red, +Y White, +Z Green (-Z Blue)
            let raw = simd_quatf(ix: Float(q.x), iy: Float(q.z), iz: Float(-q.y), r: Float(q.w))
            let len = raw.length
            guard len > 1e-4 else { return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) }
            return raw.normalized
        }

        func setInitialOrientation(whiteOnBottom: Bool) {
            let base = whiteOnBottom ? Self.z2Quat : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            currentDisplayQuat = base
            cubeRoot?.simdOrientation = base
        }

        func calibrate(currentGanQuat: GanQuaternion, whiteOnBottom: Bool) {
            let base = whiteOnBottom ? Self.z2Quat : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            let qScn = toSceneKitQuat(currentGanQuat)
            homeOffsetQuat = (base * qScn.inverse).normalized
            hasCalibrated = true
        }

        func updateGyro(ganQuat: GanQuaternion, enabled: Bool, whiteOnBottom: Bool) {
            guard let root = cubeRoot else { return }
            let base = whiteOnBottom ? Self.z2Quat : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            let target: simd_quatf
            if enabled {
                let qScn = toSceneKitQuat(ganQuat)
                if hasCalibrated {
                    target = (homeOffsetQuat * qScn).normalized
                } else {
                    target = (base * qScn).normalized
                }
            } else {
                target = base
            }
            currentDisplayQuat = simd_slerp(currentDisplayQuat, target, 0.35)
            root.simdOrientation = currentDisplayQuat
        }

        private func color(for face: CubeFace) -> PlatformColor {
            switch face {
            case .u: return PlatformColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 1.0) // White
            case .d: return PlatformColor(red: 1.00, green: 0.85, blue: 0.08, alpha: 1.0) // Yellow
            case .f: return PlatformColor(red: 0.04, green: 0.72, blue: 0.34, alpha: 1.0) // Green
            case .b: return PlatformColor(red: 0.06, green: 0.38, blue: 0.92, alpha: 1.0) // Blue
            case .r: return PlatformColor(red: 0.89, green: 0.15, blue: 0.18, alpha: 1.0) // Red
            case .l: return PlatformColor(red: 1.00, green: 0.45, blue: 0.05, alpha: 1.0) // Orange
            }
        }
    }
}

#if os(macOS)
extension CubeSceneView: NSViewRepresentable {
    public func makeNSView(context: Context) -> SCNView {
        buildSCNView(coordinator: context.coordinator)
    }

    public func updateNSView(_ scnView: SCNView, context: Context) {
        updateSCNView(scnView, coordinator: context.coordinator)
    }
}
#else
extension CubeSceneView: UIViewRepresentable {
    public func makeUIView(context: Context) -> SCNView {
        buildSCNView(coordinator: context.coordinator)
    }

    public func updateUIView(_ scnView: SCNView, context: Context) {
        updateSCNView(scnView, coordinator: context.coordinator)
    }
}
#endif
