import Foundation
import Testing
@testable import GANCubeCore

@Suite("GAN Cube Core & Protocol Tests")
struct GANCubeCoreTests {

    @Test("F R moves match gan-web-bluetooth Kociemba reference vector")
    func frMoveMatchesGanWebBluetoothVector() {
        var state = CubeState.solved
        state.apply(CubeMove(face: .f, amount: .cw))
        state.apply(CubeMove(face: .r, amount: .cw))
        #expect(state.kociembaString == "UUFUUFLLFUUURRRRRRFFRFFDFFDRRBDDBDDBLLDLLDLLDLBBUBBUBB")

        let cp = [0, 5, 2, 1, 7, 4, 6, 3]
        let co = [1, 2, 0, 2, 1, 1, 0, 2]
        let ep = [1, 9, 2, 3, 11, 8, 6, 7, 4, 5, 10, 0]
        let eo = [1, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0]
        #expect(
            GanProtocolUtils.toKociembaFacelets(cp: cp, co: co, ep: ep, eo: eo)
            == "UUFUUFLLFUUURRRRRRFFRFFDFFDRRBDDBDDBLLDLLDLLDLBBUBBUBB"
        )
    }

    @Test("All 6 faces have order 4 and exact inverse")
    func allSixFacesOrder4AndInverse() {
        for face in CubeFace.allCases {
            var state = CubeState.solved
            let cw = CubeMove(face: face, amount: .cw)
            for _ in 0..<4 { state.apply(cw) }
            #expect(state.isSolved)

            state.apply(cw)
            #expect(!state.isSolved)
            state.apply(cw.inverse)
            #expect(state.isSolved)
        }
    }

    @Test("Sexy move (R U R' U') has order 6")
    func sexyMoveOrder6() {
        let sexy = CubeMove.parseSequence("R U R' U'")
        var state = CubeState.solved
        for _ in 0..<6 {
            state = state.applying(sexy)
        }
        #expect(state.isSolved)
    }

    @Test("All built-in PLL/OLL/F2L algorithms parse and invert cleanly")
    func allLibraryAlgorithmsAreValidAndInvertible() {
        for alg in AlgorithmLibrary.all {
            #expect(!alg.moves.isEmpty)
            let setup = alg.caseState
            let solved = setup.applying(alg.moves)
            #expect(solved.isSolved)
        }
    }

    @Test("GAN AES-128-CBC chunk encrypter round-trips 16-byte and 20-byte packets")
    func ganAESRoundTrip16And20Bytes() throws {
        let encrypter = try GanCubeEncrypter(macAddress: "AA:BB:CC:DD:EE:FF")

        let msg16: [UInt8] = [0x68, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F]
        let enc16 = try encrypter.encrypt(msg16)
        #expect(enc16 != msg16)
        #expect(try encrypter.decrypt(enc16) == msg16)

        let msg20: [UInt8] = [0xDD, 0x04, 0x00, 0xED, 0x00, 0x00, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14]
        let enc20 = try encrypter.encrypt(msg20)
        #expect(enc20 != msg20)
        #expect(try encrypter.decrypt(enc20) == msg20)
    }

    @Test("MAC address extraction from CoreBluetooth ManufacturerData matches GAN spec")
    func macExtractionFromManufacturerData() throws {
        let raw = Data([0x01, 0x02, 0x10, 0x20, 0x30, 0xFF, 0xEE, 0xDD, 0xCC, 0xBB, 0xAA, 0x99, 0x88])
        #expect(GanCubeEncrypter.isGanManufacturerData(raw))
        let mac = GanCubeEncrypter.extractMAC(fromManufacturerData: raw)
        #expect(mac == "AA:BB:CC:DD:EE:FF")

        let salt = try GanCubeEncrypter.salt(fromMACAddress: mac!)
        #expect(salt == [0xFF, 0xEE, 0xDD, 0xCC, 0xBB, 0xAA])
    }

    @Test("GAN Gen4 driver decodes FACELETS, MOVE, and BATTERY packets")
    @MainActor
    func gen4FaceletsMoveBatteryDecoding() {
        let driver = GanGen4ProtocolDriver()

        func writeBits(_ buf: inout [UInt8], startBit: Int, length: Int, value: Int) {
            for i in 0..<length {
                let bit = (value >> (length - 1 - i)) & 1
                let idx = startBit + i
                if bit == 1 {
                    buf[idx >> 3] |= UInt8(1 << (7 - (idx & 7)))
                }
            }
        }

        // 1. FACELETS (0xED)
        var faceletsBytes = [UInt8](repeating: 0, count: 20)
        faceletsBytes[0] = 0xED
        faceletsBytes[1] = 16
        faceletsBytes[2] = 0x01
        for i in 0..<7 { writeBits(&faceletsBytes, startBit: 32 + i * 3, length: 3, value: i) }
        for i in 0..<11 { writeBits(&faceletsBytes, startBit: 69 + i * 4, length: 4, value: i) }

        let faceletsEvents = driver.handleStateEvent(transport: nil, decryptedMessage: faceletsBytes, timestampMs: 1000)
        #expect(faceletsEvents.count == 1)
        if case .facelets(let payload) = faceletsEvents[0] {
            #expect(payload.facelets == CubeState.solved.kociembaString)
            #expect(payload.serial == 1)
        } else {
            Issue.record("Expected FACELETS event")
        }

        // 2. MOVE (0x01): R'
        var moveBytes = [UInt8](repeating: 0, count: 20)
        moveBytes[0] = 0x01
        moveBytes[1] = 8
        moveBytes[2] = 0xE8; moveBytes[3] = 0x03 // 1000ms LE
        moveBytes[6] = 0x02; moveBytes[7] = 0x00 // serial=2
        writeBits(&moveBytes, startBit: 64, length: 2, value: 1)  // CCW
        writeBits(&moveBytes, startBit: 66, length: 6, value: 32) // R face
        let moveEvents = driver.handleStateEvent(transport: nil, decryptedMessage: moveBytes, timestampMs: 1100)
        #expect(moveEvents.count == 1)
        if case .move(let payload) = moveEvents[0] {
            #expect(payload.move == "R'")
            #expect(payload.cubeTimestampMs == 1000)
        } else {
            Issue.record("Expected MOVE event")
        }

        // 3. BATTERY (0xEF)
        var batBytes = [UInt8](repeating: 0, count: 20)
        batBytes[0] = 0xEF
        batBytes[1] = 2
        batBytes[3] = 87
        let batEvents = driver.handleStateEvent(transport: nil, decryptedMessage: batBytes, timestampMs: 1200)
        if case .battery(let level, _) = batEvents.first {
            #expect(level == 87)
        } else {
            Issue.record("Expected BATTERY event")
        }
    }

    @Test("Scramble tracker supports R2 half-turns and mistake recovery")
    func scrambleTrackerHalfTurnAndRecovery() {
        let target = CubeMove.parseSequence("R2 U'")
        var tracker = ScrambleTracker(targetMoves: target)

        tracker.applyMove(CubeMove(face: .r, amount: .ccw))
        #expect(tracker.currentIndex == 0)
        #expect(tracker.halfTurnCompleted != nil)

        tracker.applyMove(CubeMove(face: .r, amount: .ccw))
        #expect(tracker.currentIndex == 1)
        #expect(tracker.halfTurnCompleted == nil)

        tracker.applyMove(CubeMove(face: .f, amount: .cw))
        #expect(tracker.hasMistake)
        #expect(tracker.recoveryMoves == [CubeMove(face: .f, amount: .ccw)])

        tracker.applyMove(CubeMove(face: .f, amount: .ccw))
        #expect(!tracker.hasMistake)

        tracker.applyMove(CubeMove(face: .u, amount: .ccw))
        #expect(tracker.isCompleted)
    }

    @Test("CFOP analyzer segments OLL and PLL accurately")
    func cfopAnalyzerSegmentsOLLAndPLL() {
        let pllMoves = CubeMove.parseSequence("R U R' U' R' F R2 U' R' U' R U R' F'")
        let ollMoves = CubeMove.parseSequence("R U R' U R U2 R'")
        let setup = CubeMove.invertSequence(ollMoves + pllMoves)
        let scrambled = CubeState.solved.applying(setup)

        var timestamped: [TimestampedMove] = []
        var ts: Int64 = 100
        for m in (ollMoves + pllMoves) {
            timestamped.append(TimestampedMove(move: m, timestampMs: ts))
            ts += 100
        }

        let analysis = CFOPAnalyzer.analyze(initialState: scrambled, moves: timestamped, totalDurationMs: ts)
        #expect(analysis.crossFace == .d)
        #expect(analysis.stage(.cross)?.moveCount == 0)
        #expect(analysis.stage(.f2l)?.moveCount == 0)
        #expect((analysis.stage(.oll)?.moveCount ?? 0) > 0)
        #expect((analysis.stage(.pll)?.moveCount ?? 0) > 0)
    }

    @Test("WhiteBottomMapper commutes exactly with all 18 cube moves across all 4 y-rotations")
    func whiteBottomMapperCommutesWithAllMoves() {
        let base = CubeState.solved.applying(CubeMove.parseSequence("R U F' D2 L B' R2 U'"))
        #expect(WhiteBottomMapper.mapState(WhiteBottomMapper.mapState(base)) == base)

        for yRot in 0..<4 {
            for face in CubeFace.allCases {
                for amount in [TurnAmount.cw, .ccw, .double] {
                    let ganMove = CubeMove(face: face, amount: amount)
                    let viewMove = WhiteBottomMapper.ganToViewMove(ganMove, yRot: yRot)
                    #expect(WhiteBottomMapper.viewToGanMove(viewMove, yRot: yRot) == ganMove)

                    let lhs = WhiteBottomMapper.ganToViewState(base.applying(ganMove), yRot: yRot)
                    let rhs = WhiteBottomMapper.ganToViewState(base, yRot: yRot).applying(viewMove)
                    #expect(lhs == rhs, "Commutation failed for \(ganMove.notation) at yRot=\(yRot)")
                }
            }
        }
    }

    @Test("All 57 OLL algorithms are unique and preserve F2L, and all 21 PLL algorithms preserve F2L + OLL")
    func libraryAlgorithmsPreserveLowerLayers() {
        #expect(AlgorithmLibrary.ollAlgorithms.count == 57)
        #expect(AlgorithmLibrary.pllAlgorithms.count == 21)

        var seenPatterns = Set<String>()
        for alg in AlgorithmLibrary.ollAlgorithms {
            let st = CubeState.solved.applying(alg.moves)
            #expect(CFOPAnalyzer.isF2LSolved(in: st, crossFace: .d), "OLL \(alg.name) broke F2L!")

            // Canonical OLL pattern across 4 AUF rotations
            var cur = alg.caseState
            var variants: [String] = []
            let topIndices = Array(0..<9) + [9, 10, 11, 18, 19, 20, 36, 37, 38, 45, 46, 47]
            for _ in 0..<4 {
                variants.append(topIndices.map { cur.facelets[$0] == .u ? "1" : "0" }.joined())
                cur.apply(CubeMove(face: .u, amount: .cw))
            }
            let canonical = variants.min()!
            #expect(seenPatterns.insert(canonical).inserted, "Duplicate OLL pattern found for \(alg.name)")
        }
        #expect(seenPatterns.count == 57)

        for alg in AlgorithmLibrary.pllAlgorithms {
            let st = CubeState.solved.applying(alg.moves)
            #expect(CFOPAnalyzer.isOLLSolved(in: st, crossFace: .d), "PLL \(alg.name) broke F2L or OLL!")
        }
    }

    @Test("CFOPGuideSolver solves 100 random scrambles end-to-end with 1-step OLL (White Cross -> F2L -> 1-Look OLL -> PLL)")
    func cfopGuideSolverSolves100RandomScrambles() {
        for trial in 0..<100 {
            let scramble = ScrambleGenerator.generate(length: 20)
            let startGan = CubeState.solved.applying(scramble)
            let plan = CFOPGuideSolver.plan(forGanState: startGan)
            #expect(!plan.allRemainingSteps.isEmpty, "Trial \(trial): plan should have steps")

            // Verify 1-Look OLL: at most 1 OLL step ever!
            let ollSteps = plan.allRemainingSteps.filter { $0.stage == .oll }
            #expect(ollSteps.count <= 1, "Trial \(trial): OLL must be 1 step, got \(ollSteps.count)")

            var ganState = startGan
            for step in plan.allRemainingSteps {
                ganState = ganState.applying(step.ganMoves)
                if step.stage == .cross {
                    #expect(CFOPAnalyzer.isCrossSolved(in: ganState, crossFace: .u), "Trial \(trial): Cross failed after \(step.title)")
                }
            }
            if !ganState.isSolved {
                let stages = plan.allRemainingSteps.map { "\($0.stage.rawValue):\($0.caseName ?? $0.title)(\(CubeMove.formatSequence($0.userMoves)))" }.joined(separator: " | ")
                let userEnd = WhiteBottomMapper.mapState(ganState)
                Issue.record("Trial \(trial) failed! cross=\(CFOPAnalyzer.isCrossSolved(in: userEnd, crossFace: .d)) f2l=\(CFOPAnalyzer.solvedF2LPairsCount(in: userEnd, crossFace: .d)) oll=\(CFOPAnalyzer.isOLLSolved(in: userEnd, crossFace: .d)) steps=[\(stages)]")
                break
            }
        }
    }

    @Test("F2L guide never uses B moves and solves front slots first using y/y'/y2 rotations")
    func f2lGuideNeverUsesBMovesAndUsesFrontSlots() {
        for trial in 0..<100 {
            let scramble = ScrambleGenerator.generate(length: 20)
            let ganState = CubeState.solved.applying(scramble)
            let plan = CFOPGuideSolver.plan(forGanState: ganState)
            let f2lSteps = plan.allRemainingSteps.filter { $0.stage == .f2l }

            for step in f2lSteps {
                // ZERO B moves in any F2L step!
                let hasB = step.userMoves.contains { $0.face == .b }
                #expect(!hasB, "Trial \(trial): F2L step \(step.title) must not contain B moves: \(CubeMove.formatSequence(step.userMoves))")
                // Every F2L step is solved from the front (手前右 or 手前左) via y-rotation when needed!
                #expect(step.title.contains("手前"), "Trial \(trial): F2L step should be front-facing: \(step.title)")
            }
        }
    }
}
