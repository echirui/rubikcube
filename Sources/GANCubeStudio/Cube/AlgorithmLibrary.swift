import Foundation

public enum AlgorithmCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case pll = "PLL"
    case oll = "OLL"
    case f2l = "F2L"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .pll: return "全21手順（最終層の配置）"
        case .oll: return "全57手順（1-Look OLL完備）"
        case .f2l: return "基本スロットイン手順"
        }
    }
}

public struct CubeAlgorithm: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let category: AlgorithmCategory
    public let group: String
    public let notation: String
    public let tip: String

    public var moves: [CubeMove] {
        CubeMove.parseSequence(notation)
    }

    /// Setup sequence from solved state to create this case (exact inverse of `moves`).
    public var setupMoves: [CubeMove] {
        CubeMove.invertSequence(moves)
    }

    /// Cube state representing this case (solved cube with `setupMoves` applied).
    public var caseState: CubeState {
        CubeState.solved.applying(setupMoves)
    }
}

public enum AlgorithmLibrary {
    public static let all: [CubeAlgorithm] = pllAlgorithms + ollAlgorithms + f2lAlgorithms

    public static func algorithms(for category: AlgorithmCategory) -> [CubeAlgorithm] {
        all.filter { $0.category == category }
    }

    // MARK: - Complete 21 PLLs (pure U/R/F/D/L/B moves so smart cube tracks 100% cleanly without M/wide ambiguity)
    public static let pllAlgorithms: [CubeAlgorithm] = [
        CubeAlgorithm(id: "pll-ua", name: "Ua Perm", category: .pll, group: "エッジのみ", notation: "R U' R U R U R U' R' U' R2", tip: "3エッジ反時計回り。右手RU連打の基本手順。"),
        CubeAlgorithm(id: "pll-ub", name: "Ub Perm", category: .pll, group: "エッジのみ", notation: "R2 U R U R' U' R' U' R' U R'", tip: "3エッジ時計回り。Uaの逆手順。"),
        CubeAlgorithm(id: "pll-h", name: "H Perm", category: .pll, group: "エッジのみ", notation: "R2 U2 R U2 R2 U2 R2 U2 R U2 R2", tip: "対面エッジ2組交換（RU版）。"),
        CubeAlgorithm(id: "pll-z", name: "Z Perm", category: .pll, group: "エッジのみ", notation: "R' U' R U' R U R U' R' U R U R2 U' R'", tip: "隣接エッジ2組交換（RU版）。"),

        CubeAlgorithm(id: "pll-aa", name: "Aa Perm", category: .pll, group: "コーナーのみ", notation: "R' F R' B2 R F' R' B2 R2", tip: "3コーナー交換（ヘッドライト左奥）。"),
        CubeAlgorithm(id: "pll-ab", name: "Ab Perm", category: .pll, group: "コーナーのみ", notation: "R2 B2 R F R' B2 R F' R", tip: "Aa Permの逆手順。"),
        CubeAlgorithm(id: "pll-e", name: "E Perm", category: .pll, group: "コーナーのみ", notation: "R B' R' F R B R' F' R B R' F R B' R' F'", tip: "対角コーナー2組交換（持ち替えなしRFB版）。"),

        CubeAlgorithm(id: "pll-t", name: "T Perm", category: .pll, group: "隣接コーナー交換", notation: "R U R' U' R' F R2 U' R' U' R U R' F'", tip: "最頻出・最速PLLの一つ。Sexy + Sledge派生。"),
        CubeAlgorithm(id: "pll-jb", name: "Jb Perm", category: .pll, group: "隣接コーナー交換", notation: "R U R' F' R U R' U' R' F R2 U' R' U'", tip: "T Permの前半と後半を入れ替えた超高速手順。"),
        CubeAlgorithm(id: "pll-ja", name: "Ja Perm", category: .pll, group: "隣接コーナー交換", notation: "L' U' L F L' U' L U L F' L2 U L U", tip: "Jb Permの左手ミラー版。"),
        CubeAlgorithm(id: "pll-f", name: "F Perm", category: .pll, group: "隣接コーナー交換", notation: "R' U' F' R U R' U' R' F R2 U' R' U' R U R' U R", tip: "R' U' F' + T Perm前半の変形。"),
        CubeAlgorithm(id: "pll-ra", name: "Ra Perm", category: .pll, group: "隣接コーナー交換", notation: "R U' R' U' R U R D R' U' R D' R' U2 R' U'", tip: "D面トリガーを使う人気Ra手順。"),
        CubeAlgorithm(id: "pll-rb", name: "Rb Perm", category: .pll, group: "隣接コーナー交換", notation: "R' U2 R U2 R' F R U R' U' R' F' R2 U'", tip: "R' U2 R U2 から始まるリズム良い手順。"),

        CubeAlgorithm(id: "pll-y", name: "Y Perm", category: .pll, group: "対角コーナー交換", notation: "F R U' R' U' R U R' F' R U R' U' R' F R F'", tip: "OLL37 + OLL33の組み合わせ。"),
        CubeAlgorithm(id: "pll-v", name: "V Perm", category: .pll, group: "対角コーナー交換", notation: "R' U R' U' R D' R' D R' U D' R2 U' R2 D R2", tip: "持ち替えなしRUD版V Perm。"),
        CubeAlgorithm(id: "pll-na", name: "Na Perm", category: .pll, group: "対角コーナー交換", notation: "R U R' U R U R' F' R U R' U' R' F R2 U' R' U2 R U' R'", tip: "R U R' U + Jb Perm + セットアップ戻し。"),
        CubeAlgorithm(id: "pll-nb", name: "Nb Perm", category: .pll, group: "対角コーナー交換", notation: "R' U R U' R' F' U' F R U R' F R' F' R U' R", tip: "左右対称ブロックのNb Perm。"),

        CubeAlgorithm(id: "pll-ga", name: "Ga Perm", category: .pll, group: "G Perm系", notation: "R2 U R' U R' U' R U' R2 D U' R' U R D'", tip: "RUD標準Ga手順。"),
        CubeAlgorithm(id: "pll-gb", name: "Gb Perm", category: .pll, group: "G Perm系", notation: "R' U' R U D' R2 U R' U R U' R U' R2 D", tip: "Gaの逆手順。"),
        CubeAlgorithm(id: "pll-gc", name: "Gc Perm", category: .pll, group: "G Perm系", notation: "R2 U' R U' R U R' U R2 D' U R U' R' D", tip: "RUD標準Gc手順。"),
        CubeAlgorithm(id: "pll-gd", name: "Gd Perm", category: .pll, group: "G Perm系", notation: "R U R' U' D R2 U' R U' R' U R' U R2 D'", tip: "Gcの逆手順。")
    ]

    // MARK: - Complete 57 1-Look OLLs (pure outer-face U/R/F/D/L/B moves, zero cube rotation, 100% F2L-preserving)
    public static let ollAlgorithms: [CubeAlgorithm] = [
        // 2-Look OCLL (7 cases: Yellow Cross already done)
        CubeAlgorithm(id: "oll-27", name: "OLL 27 (Sune)", category: .oll, group: "2-Look OCLL", notation: "R U R' U R U2 R'", tip: "最重要OLL。魚の形・右前に黄色。"),
        CubeAlgorithm(id: "oll-26", name: "OLL 26 (Antisune)", category: .oll, group: "2-Look OCLL", notation: "R U2 R' U' R U' R'", tip: "Suneの逆手順。"),
        CubeAlgorithm(id: "oll-21", name: "OLL 21 (H / Double Headlights)", category: .oll, group: "2-Look OCLL", notation: "R U R' U R U' R' U R U2 R'", tip: "前後両方にヘッドライト。"),
        CubeAlgorithm(id: "oll-22", name: "OLL 22 (Pi / Bruno)", category: .oll, group: "2-Look OCLL", notation: "R U2 R2 U' R2 U' R2 U2 R", tip: "左にヘッドライト、右前後に黄色。"),
        CubeAlgorithm(id: "oll-23", name: "OLL 23 (Headlights / U)", category: .oll, group: "2-Look OCLL", notation: "R2 D R' U2 R D' R' U2 R'", tip: "正面にヘッドライト2つ。"),
        CubeAlgorithm(id: "oll-24", name: "OLL 24 (Chameleon / T)", category: .oll, group: "2-Look OCLL", notation: "L F R' F' L' F R F'", tip: "前後外向きのコーナー2つ。"),
        CubeAlgorithm(id: "oll-25", name: "OLL 25 (Bowtie / L)", category: .oll, group: "2-Look OCLL", notation: "F' L F R' F' L' F R", tip: "対角2コーナー反転。"),

        // All Edges Oriented / Corners Oriented (2 cases)
        CubeAlgorithm(id: "oll-28", name: "OLL 28 (Stealth / Arrow)", category: .oll, group: "コーナー済", notation: "L F R' F' R L' U R U' R'", tip: "4コーナー完成・隣接2エッジ反転。"),
        CubeAlgorithm(id: "oll-57", name: "OLL 57 (H / Mummy)", category: .oll, group: "コーナー済", notation: "R U R' U' R' L F R F' L'", tip: "4コーナー完成・対面2エッジ反転。"),

        // T-Shapes (2 cases)
        CubeAlgorithm(id: "oll-33", name: "OLL 33 (Key / T型)", category: .oll, group: "T型", notation: "R U R' U' R' F R F'", tip: "Sexy Move + Sledgehammer の超定番。"),
        CubeAlgorithm(id: "oll-45", name: "OLL 45 (Suit Up / T型)", category: .oll, group: "T型", notation: "F R U R' U' F'", tip: "最も有名な F + Sexy + F'。"),

        // P-Shapes (4 cases)
        CubeAlgorithm(id: "oll-31", name: "OLL 31 (Couch / P型)", category: .oll, group: "P型", notation: "R' U' F U R U' R' F' R", tip: "右向きのP字型。"),
        CubeAlgorithm(id: "oll-32", name: "OLL 32 (Anti-Couch / P型)", category: .oll, group: "P型", notation: "R U B' U' R' U R B R'", tip: "左向きのP字型。"),
        CubeAlgorithm(id: "oll-43", name: "OLL 43 (Anti-P / P型)", category: .oll, group: "P型", notation: "R' U' F' U F R", tip: "6手超高速P型OLL。"),
        CubeAlgorithm(id: "oll-44", name: "OLL 44 (P-Shape Front)", category: .oll, group: "P型", notation: "F U R U' R' F'", tip: "F + Inverse Sexy + F'。"),

        // Square Shapes (2 cases)
        CubeAlgorithm(id: "oll-5", name: "OLL 5 (Right Back Square)", category: .oll, group: "スクエア型", notation: "L' B2 R B R' B L", tip: "2×2ブロック型の基本7手手順。"),
        CubeAlgorithm(id: "oll-6", name: "OLL 6 (Right Front Square)", category: .oll, group: "スクエア型", notation: "L F2 R' F' R F' L'", tip: "OLL 5 の前後対称パターン。"),

        // Small Lightning Shapes (4 cases)
        CubeAlgorithm(id: "oll-7", name: "OLL 7 (Wide Sune / 雷型)", category: .oll, group: "雷型", notation: "L F R' F R F2 L'", tip: "ワイドSune相当の7手高速手順。"),
        CubeAlgorithm(id: "oll-8", name: "OLL 8 (Left Wide Sune / 雷型)", category: .oll, group: "雷型", notation: "R' F' L F' L' F2 R", tip: "OLL 7 の左右ミラー版。"),
        CubeAlgorithm(id: "oll-11", name: "OLL 11 (Downstairs / 雷型)", category: .oll, group: "雷型", notation: "L' R2 B R' B R B2 R' B R' L", tip: "階段状の小雷型。"),
        CubeAlgorithm(id: "oll-12", name: "OLL 12 (Upstairs / 雷型)", category: .oll, group: "雷型", notation: "R' L R' F' R F' R' F2 R F' R L'", tip: "OLL 11 の対称パターン。"),

        // Fish Shapes (4 cases)
        CubeAlgorithm(id: "oll-9", name: "OLL 9 (Kite / 魚型)", category: .oll, group: "魚型", notation: "R U R' U' R' F R2 U R' U' F'", tip: "T Perm 前半に近いリズムの良い魚型。"),
        CubeAlgorithm(id: "oll-10", name: "OLL 10 (Anti-Kite / 魚型)", category: .oll, group: "魚型", notation: "R U R' U R' F R F' R U2 R'", tip: "Sledge + R U2 R' の流れ。"),
        CubeAlgorithm(id: "oll-35", name: "OLL 35 (Fish Salad)", category: .oll, group: "魚型", notation: "R U2 R2 F R F' R U2 R'", tip: "R U2 + Sledge 系の高速魚型。"),
        CubeAlgorithm(id: "oll-37", name: "OLL 37 (Mounted Fish)", category: .oll, group: "魚型", notation: "F R U' R' U' R U R' F'", tip: "Y Perm の前半部分。"),

        // Knight Move Shapes (4 cases)
        CubeAlgorithm(id: "oll-13", name: "OLL 13 (Gun / ナイト型)", category: .oll, group: "ナイト型", notation: "F U R U' R2 F' R U R U' R'", tip: "銃の形をしたナイト型。"),
        CubeAlgorithm(id: "oll-14", name: "OLL 14 (Anti-Gun / ナイト型)", category: .oll, group: "ナイト型", notation: "R' F R U R' F' R F U' F'", tip: "OLL 13 の対称パターン。"),
        CubeAlgorithm(id: "oll-15", name: "OLL 15 (Squeegee / ナイト型)", category: .oll, group: "ナイト型", notation: "R' F' R L' U' L U R' F R", tip: "左Lトリガーを使ったナイト型。"),
        CubeAlgorithm(id: "oll-16", name: "OLL 16 (Anti-Squeegee / ナイト型)", category: .oll, group: "ナイト型", notation: "L F L' R U R' U' L F' L'", tip: "右Sexyを使ったナイト型。"),

        // C-Shapes (2 cases)
        CubeAlgorithm(id: "oll-34", name: "OLL 34 (City / C型)", category: .oll, group: "C型", notation: "R U R2 U' R' F R U R U' F'", tip: "C字型の定番手順。"),
        CubeAlgorithm(id: "oll-46", name: "OLL 46 (Seein' Headlights / C型)", category: .oll, group: "C型", notation: "R' U' R' F R F' U R", tip: "8手の高速C字型OLL。"),

        // W-Shapes (2 cases)
        CubeAlgorithm(id: "oll-36", name: "OLL 36 (Sea Mew / W型)", category: .oll, group: "W型", notation: "L' U' L U' L' U L U L F' L' F", tip: "階段W型（左ベース）。"),
        CubeAlgorithm(id: "oll-38", name: "OLL 38 (Mario / W型)", category: .oll, group: "W型", notation: "R U R' U R U' R' U' R' F R F'", tip: "階段W型（右ベース）。"),

        // Big Lightning Shapes (2 cases)
        CubeAlgorithm(id: "oll-39", name: "OLL 39 (Fung / 大雷型)", category: .oll, group: "大雷型", notation: "L F' L' U' L U F U' L'", tip: "9手の大雷型（左）。"),
        CubeAlgorithm(id: "oll-40", name: "OLL 40 (Anti-Fung / 大雷型)", category: .oll, group: "大雷型", notation: "R' F R U R' U' F' U R", tip: "9手の大雷型（右）。"),

        // Awkward Shapes (4 cases)
        CubeAlgorithm(id: "oll-29", name: "OLL 29 (Spotted Chameleon)", category: .oll, group: "変則型", notation: "R U R' U' R U' R' F' U' F R U R'", tip: "変則型（ヘッドライト付き）。"),
        CubeAlgorithm(id: "oll-30", name: "OLL 30 (Anti-Spotted Chameleon)", category: .oll, group: "変則型", notation: "F U R U2 R' U' R U2 R' U' F'", tip: "F + R U R' 系 2回 + F'。"),
        CubeAlgorithm(id: "oll-41", name: "OLL 41 (Awkward Fish)", category: .oll, group: "変則型", notation: "R U R' U R U2 R' F R U R' U' F'", tip: "Sune + OLL 45 の組み合わせ。"),
        CubeAlgorithm(id: "oll-42", name: "OLL 42 (Lefty Awkward Fish)", category: .oll, group: "変則型", notation: "R' U' R U' R' U2 R F R U R' U' F'", tip: "Back Sune + OLL 45 の組み合わせ。"),

        // Small L-Shapes (6 cases)
        CubeAlgorithm(id: "oll-47", name: "OLL 47 (Anti-Breakneck / 小L型)", category: .oll, group: "小L型", notation: "F' L' U' L U L' U' L U F", tip: "F' + 左Sexy 2回 + F。"),
        CubeAlgorithm(id: "oll-48", name: "OLL 48 (Breakneck / 小L型)", category: .oll, group: "小L型", notation: "F R U R' U' R U R' U' F'", tip: "F + 右Sexy 2回 + F'。"),
        CubeAlgorithm(id: "oll-49", name: "OLL 49 (Right Back Squeezy / 小L型)", category: .oll, group: "小L型", notation: "L F' L2 B L2 F L2 B' L", tip: "小L型（バー付き）。"),
        CubeAlgorithm(id: "oll-50", name: "OLL 50 (Right Front Squeezy / 小L型)", category: .oll, group: "小L型", notation: "L' B L2 F' L2 B' L2 F L'", tip: "OLL 49 の対称パターン。"),
        CubeAlgorithm(id: "oll-53", name: "OLL 53 (Frying Pan / 小L型)", category: .oll, group: "小L型", notation: "R' F2 L F L' F' L F L' F R", tip: "フライパン型（左）。"),
        CubeAlgorithm(id: "oll-54", name: "OLL 54 (Anti-Frying Pan / 小L型)", category: .oll, group: "小L型", notation: "L F2 R' F' R F R' F' R F' L'", tip: "フライパン型（右）。"),

        // I-Shapes (4 cases)
        CubeAlgorithm(id: "oll-51", name: "OLL 51 (Bottlecap / I型)", category: .oll, group: "I型", notation: "F U R U' R' U R U' R' F'", tip: "F + 逆Sexy 2回 + F'。"),
        CubeAlgorithm(id: "oll-52", name: "OLL 52 (Rice Cooker / I型)", category: .oll, group: "I型", notation: "R U R' U R U' B U' B' R'", tip: "横バー＋縦ヘッドライトのI型。"),
        CubeAlgorithm(id: "oll-55", name: "OLL 55 (Highway / I型)", category: .oll, group: "I型", notation: "R U2 R2 U' R U' R' U2 F R F'", tip: "両サイドに3連バーのI型。"),
        CubeAlgorithm(id: "oll-56", name: "OLL 56 (Streetlights / I型)", category: .oll, group: "I型", notation: "L F L' U R U' R' U R U' R' L F' L'", tip: "両サイドにヘッドライトのI型。"),

        // Dot OLLs (8 cases: 0 U edges oriented)
        CubeAlgorithm(id: "oll-1", name: "OLL 1 (Runway / ドット)", category: .oll, group: "ドット系", notation: "R U2 R2 F R F' U2 R' F R F'", tip: "両サイドに3連バーのドットOLL。"),
        CubeAlgorithm(id: "oll-2", name: "OLL 2 (Zamboni / ドット)", category: .oll, group: "ドット系", notation: "F R U R' U' F' B U L U' L' B'", tip: "OLL 45 + 背面OLL 44 のドット手順。"),
        CubeAlgorithm(id: "oll-3", name: "OLL 3 (Anti-Mouse / ドット)", category: .oll, group: "ドット系", notation: "B U L U' L' B' U' F R U R' U' F'", tip: "コーナー1つ上向きのドットOLL。"),
        CubeAlgorithm(id: "oll-4", name: "OLL 4 (Mouse / ドット)", category: .oll, group: "ドット系", notation: "B U L U' L' B' U F R U R' U' F'", tip: "OLL 3 の逆向きドットOLL。"),
        CubeAlgorithm(id: "oll-17", name: "OLL 17 (Slash / ドット)", category: .oll, group: "ドット系", notation: "R U R' U R' F R F' U2 R' F R F'", tip: "対角2コーナー上向きのドットOLL。"),
        CubeAlgorithm(id: "oll-18", name: "OLL 18 (Crown / ドット)", category: .oll, group: "ドット系", notation: "L F R' F R F2 L2 B' R B' R' B2 L", tip: "王冠型のドットOLL。"),
        CubeAlgorithm(id: "oll-19", name: "OLL 19 (Bunny / ドット)", category: .oll, group: "ドット系", notation: "L' R B R B R' B' R' L R' F R F'", tip: "うさぎ型のドットOLL。"),
        CubeAlgorithm(id: "oll-20", name: "OLL 20 (X / Checkers / ドット)", category: .oll, group: "ドット系", notation: "L F R' F' R2 L2 B R B' R' B' R' L", tip: "4コーナー完成・4エッジ反転のX型ドットOLL。")
    ]

    // MARK: - Key F2L Inserts & Triggers
    public static let f2lAlgorithms: [CubeAlgorithm] = [
        CubeAlgorithm(id: "f2l-1", name: "F2L #1 基本右インサート", category: .f2l, group: "基本インサート", notation: "U R U' R'", tip: "FRスロットへの基本4手インサート。"),
        CubeAlgorithm(id: "f2l-2", name: "F2L #2 基本左インサート", category: .f2l, group: "基本インサート", notation: "U' F' U F", tip: "FRスロットへのF面基本インサート。"),
        CubeAlgorithm(id: "f2l-3", name: "F2L #3 スレッジハンマー挿入", category: .f2l, group: "基本インサート", notation: "R' F R F'", tip: "エッジEO反転を兼ねた挿入。"),
        CubeAlgorithm(id: "f2l-4", name: "F2L #4 セクシーインサート", category: .f2l, group: "コーナー上向き", notation: "R U R' U' R U R' U' R U R'", tip: "コーナー白上向き＋分離ペア。"),
        CubeAlgorithm(id: "f2l-5", name: "F2L #5 コーナー上向きペア化", category: .f2l, group: "コーナー上向き", notation: "R U2 R' U' R U R'", tip: "白上向きコーナーをU2でエッジと結合。"),
        CubeAlgorithm(id: "f2l-6", name: "F2L #6 隣接同色エッジ分離", category: .f2l, group: "ペア分離", notation: "U' R U R' U2 R U' R'", tip: "くっついた同色ペアを一度離して結合。"),
        CubeAlgorithm(id: "f2l-7", name: "F2L #7 スロット内コーナー修正", category: .f2l, group: "スロット内修正", notation: "R U' R' U R U' R'", tip: "スロットに入っているコーナーを出しつつ結合。"),
        CubeAlgorithm(id: "f2l-8", name: "F2L #8 背面BRスロット挿入", category: .f2l, group: "背面スロット", notation: "U' R' U R", tip: "持ち替えなしで後ろ右(BR)へ入れる基本手順。")
    ]
}
