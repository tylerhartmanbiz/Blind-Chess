import Foundation

// Synthetic corpus: real legal moves from several positions, said many ways, then
// passed through a "noisy recognizer" that makes the substitutions speech engines
// really make (homophones, accent-driven confusions, dropped/extra words).
// Deterministic (seeded) so results are comparable between runs.

struct RNG {
    var state: UInt64
    mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state >> 33 }
    mutating func chance(_ p: Double) -> Bool { Double(next() % 10_000) / 10_000.0 < p }
    mutating func pick<T>(_ a: [T]) -> T { a[Int(next() % UInt64(a.count))] }
}

let genPositions = [
    START, AFTER_E4_E5, CASTLE_READY, BLACK_CASTLE_READY, TWO_KNIGHTS_D2, PROMO, EXD5, EP, BLACK_START,
    "r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq -",
    "r2q1rk1/pp2bppp/2n1bn2/3pp3/3P4/2N1PN2/PPQBBPPP/R3K2R w KQ -",
    "6k1/5ppp/8/8/8/8/1q3PPP/R5K1 w - -",
]

let enPiece: [PieceKind: String] = [.pawn: "pawn", .knight: "knight", .bishop: "bishop", .rook: "rook", .queen: "queen", .king: "king"]
let esPiece: [PieceKind: String] = [.pawn: "peón", .knight: "caballo", .bishop: "alfil", .rook: "torre", .queen: "dama", .king: "rey"]
let nato = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel"]
let rankWords = ["one", "two", "three", "four", "five", "six", "seven", "eight"]
let esRanks = ["uno", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho"]
let files = ["a", "b", "c", "d", "e", "f", "g", "h"]

/// Recognizer confusions: word -> what an engine might output instead.
let confusions: [String: [String]] = [
    "pawn": ["porn", "pond", "pawns", "palm", "pown"], "knight": ["night", "nite", "knights", "nights"],
    "bishop": ["bishops", "bishup", "bishap"], "rook": ["rock", "brook", "ruck", "rooks"],
    "queen": ["queens", "kween", "quinn"], "king": ["kings", "kin"], "takes": ["take", "takes", "took"],
    "to": ["too", "two", "do", "the"],
    "a": ["hey", "eh", "ay"], "b": ["be", "bee"], "c": ["see", "sea", "si"], "d": ["the", "dee", "di"],
    "e": ["he", "ee", "eat"], "f": ["if", "ef", "eff"], "g": ["gee", "jee", "ge"], "h": ["age", "each", "aitch", "edge"],
    "one": ["won", "1"], "two": ["to", "too", "2"], "three": ["tree", "free", "3"], "four": ["for", "fore", "4"],
    "five": ["fife", "5"], "six": ["sex", "sics", "6"], "seven": ["7", "sevin"], "eight": ["ate", "8"],
    "1": ["one", "won"], "2": ["two", "too"], "3": ["three", "tree"], "4": ["four", "for"],
    "5": ["five", "fife"], "6": ["six", "sex"], "7": ["seven"], "8": ["eight", "ate"],
    "castle": ["castles", "castel", "cassel"], "kingside": ["king side"], "queenside": ["queen side"],
]

func applyNoise(_ phrase: String, _ rng: inout RNG, rate: Double) -> String {
    var out: [String] = []
    for w in phrase.split(separator: " ").map(String.init) {
        if rng.chance(0.04) { out.append(rng.pick(["uh", "um", "okay"])) }
        if w == "to", rng.chance(0.2) { continue } // dropped connector
        if let alts = confusions[w], rng.chance(rate) { out.append(rng.pick(alts)) } else { out.append(w) }
    }
    return out.joined(separator: " ")
}

func spokenSquare(_ f: Int, _ r: Int, style: Int) -> String {
    switch style {
    case 0: return "\(files[f])\(r + 1)"
    case 1: return "\(files[f]) \(r + 1)"
    case 2: return "\(files[f]) \(rankWords[r])"
    default: return "\(nato[f]) \(rankWords[r])"
    }
}

func expectString(_ m: LegalMove) -> String {
    if m.isCastle { return m.toFile == 6 ? "O-O" : "O-O-O" }
    return m.fromSquare + m.toSquare + (m.promotion.map { String($0.letter).lowercased() } ?? "")
}

let generatedCases: [Case] = {
    var rng = RNG(state: 2026)
    var cases: [Case] = []
    for fen in genPositions {
        let b = board(fen)
        let legal = MoveResolver.legalMoves(b).map { m -> LegalMove in
            var m = m
            if m.piece == .pawn, m.toRank == 0 || m.toRank == 7 { m.promotion = .queen }
            return m
        }
        for m in legal {
            let expect = expectString(m)
            if m.isCastle {
                let side = m.toFile == 6 ? "kingside" : "queenside"
                for p in ["castle \(side)", "castles \(side)", m.toFile == 6 ? "short castle" : "long castle"] {
                    cases.append(Case(text: p, fen: fen, expect: expect, tag: "gen-clean"))
                    cases.append(Case(text: applyNoise(p, &rng, rate: 0.35), fen: fen, expect: expect, tag: "gen-noisy"))
                }
                continue
            }
            // Does "piece + destination" pin down this move?
            let samePieceSameTarget = legal.filter { $0.piece == m.piece && $0.toFile == m.toFile && $0.toRank == m.toRank }
            let needFrom = samePieceSameTarget.count > 1
            let from = needFrom ? " \(m.fromSquare)" : ""
            let en = enPiece[m.piece]!, es = esPiece[m.piece]!
            let capture = m.captured != nil

            for style in 0..<4 {
                let sq = spokenSquare(m.toFile, m.toRank, style: style)
                var phrases = ["\(en)\(from) \(sq)", "\(en)\(from) to \(sq)"]
                if capture { phrases.append("\(en)\(from) takes \(sq)") }
                if m.piece == .pawn, !needFrom {
                    phrases.append(capture ? "\(files[m.fromFile]) takes \(sq)" : sq)
                }
                for p in phrases {
                    cases.append(Case(text: p, fen: fen, expect: expect, tag: "gen-clean"))
                    cases.append(Case(text: applyNoise(p, &rng, rate: 0.3), fen: fen, expect: expect, tag: "gen-noisy"))
                    cases.append(Case(text: applyNoise(p, &rng, rate: 0.7), fen: fen, expect: expect, tag: "gen-heavy"))
                }
            }
            // Spanish
            let esSq = "\(files[m.toFile]) \(esRanks[m.toRank])"
            cases.append(Case(text: "\(es)\(from) a \(esSq)", fen: fen, expect: expect, tag: "gen-spanish"))
            if capture { cases.append(Case(text: "\(es)\(from) come \(m.toSquare)", fen: fen, expect: expect, tag: "gen-spanish")) }
            // Typed SAN
            var san = m.piece == .pawn ? "" : String(m.piece.letter)
            if needFrom { san += m.fromSquare } else if m.piece == .pawn, capture { san += files[m.fromFile] }
            san += (capture ? "x" : "") + m.toSquare
            if m.promotion != nil { san += "=Q" }
            cases.append(Case(text: san, fen: fen, expect: expect, tag: "gen-typed"))
            if m.piece == .pawn, !capture { cases.append(Case(text: "P " + m.toSquare, fen: fen, expect: expect, tag: "gen-typed")) }
        }
    }
    return cases
}()
