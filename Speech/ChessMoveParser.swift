//
//  ChessMoveParser.swift
//  Blind Chess
//
//  Turns free-form text (typed SAN, spoken English/Spanish/French/German,
//  NATO alphabet, descriptive phrases, misheard words) into MoveIntents.
//  Pure Foundation: no iOS dependencies, so it is unit-tested on any platform
//  (see Tests/run_tests.sh).
//

import Foundation

// MARK: - Model

enum PieceKind: String, CaseIterable {
    case pawn = "Pawn", knight = "Knight", bishop = "Bishop", rook = "Rook", queen = "Queen", king = "King"

    var letter: Character {
        switch self {
        case .pawn: return "P"
        case .knight: return "N"
        case .bishop: return "B"
        case .rook: return "R"
        case .queen: return "Q"
        case .king: return "K"
        }
    }

    init?(letter: Character) {
        switch Character(letter.uppercased()) {
        case "P": self = .pawn
        case "N": self = .knight
        case "B": self = .bishop
        case "R": self = .rook
        case "Q": self = .queen
        case "K": self = .king
        default: return nil
        }
    }
}

enum CastleSide: Equatable { case kingside, queenside }

/// What the player asked for. Squares use 0-based indices (file 0 = a, rank 0 = rank 1).
/// Anything left nil is filled in by `MoveResolver` from the legal moves on the board.
struct MoveIntent: Equatable, CustomStringConvertible {
    var piece: PieceKind? = nil
    var fromFile: Int? = nil
    var fromRank: Int? = nil
    var toFile: Int? = nil
    var toRank: Int? = nil
    var isCapture = false
    var capturedPiece: PieceKind? = nil
    var castle: CastleSide? = nil
    var promotion: PieceKind? = nil
    /// "king's pawn up two" -> 2. 0 means "forward, 1 or 2 squares".
    var pawnAdvance: Int? = nil

    static func square(_ file: Int, _ rank: Int) -> String {
        "\(Character(UnicodeScalar(97 + file)!))\(rank + 1)"
    }

    var description: String {
        if let c = castle { return c == .kingside ? "O-O" : "O-O-O" }
        var s = piece.map { String($0.letter) } ?? "?"
        if let f = fromFile { s += String(Character(UnicodeScalar(97 + f)!)) }
        if let r = fromRank { s += "\(r + 1)" }
        if isCapture { s += "x" }
        if let f = toFile { s += String(Character(UnicodeScalar(97 + f)!)) }
        if let r = toRank { s += "\(r + 1)" }
        if let cp = capturedPiece { s += "(\(cp.letter))" }
        if let a = pawnAdvance { s += "^\(a)" }
        if let p = promotion { s += "=\(p.letter)" }
        return s
    }
}

// MARK: - Parser

struct ChessMoveParser {

    /// Best single interpretation, or nil.
    static func parse(_ text: String) -> MoveIntent? { candidates(text).first }

    /// Every plausible interpretation of several transcriptions (e.g. the speech
    /// recognizer's n-best list), best first, de-duplicated.
    static func candidates(alternatives: [String]) -> [MoveIntent] {
        var out: [MoveIntent] = []
        for t in alternatives {
            for c in candidates(t) where !out.contains(c) { out.append(c) }
        }
        return out
    }

    /// All plausible interpretations of one text, best first.
    static func candidates(_ raw: String) -> [MoveIntent] {
        let text = normalize(raw)
        guard !text.isEmpty else { return [] }
        if looksTyped(raw), let san = parseSAN(raw: raw, normalized: text), !san.isEmpty { return san }
        return parseSpoken(text)
    }

    /// For answering "which one?": pulls a file and/or rank out of a short reply
    /// like "the one on b", "rank one", "from d2", "bravo".
    static func parseHint(_ raw: String) -> (file: Int?, rank: Int?) {
        let text = normalize(raw)
        let compact = text.replacingOccurrences(of: " ", with: "")
        if compact.count == 2, let f = fileIndex(compact.first!), let r = rankIndex(compact.last!) { return (f, r) }
        if compact.count == 1, let f = fileIndex(compact.first!) { return (f, nil) }
        if compact.count == 1, let r = rankIndex(compact.first!) { return (nil, r) }
        let toks = tokenize(text).map(classify)
        var file: Int? = nil, rank: Int? = nil
        for strongOnly in [true, false] {
            for t in toks {
                if file == nil, let f = t.file, f.strong || !strongOnly { file = f.index }
                else if rank == nil, let r = t.rank, r.strong || !strongOnly { rank = r.index }
            }
            if file != nil || rank != nil { break }
        }
        return (file, rank)
    }

    // MARK: Normalization

    static func normalize(_ raw: String) -> String {
        var s = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
        s = s.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'")
        s = s.replacingOccurrences(of: "ß", with: "ss")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Typed / algebraic notation

    /// "Nf3", "P e4", "Ng1 f3", "e8=Q" look typed; "be 3", "ef 4" are spoken
    /// letters ("b three", "f four") and must not become Be3 / a parse failure.
    private static func looksTyped(_ raw: String) -> Bool {
        let parts = raw.split(whereSeparator: { $0 == " " })
        guard parts.count > 1 else { return true }
        return !parts.contains { p in p.count >= 2 && p.allSatisfy(\.isLetter) && !["ep"].contains(p.lowercased()) }
    }

    private static let sanRegex = try! NSRegularExpression(
        pattern: "^([pnbrqk])?([a-h])?([1-8])?(x|:)?([a-h])([1-8])(?:=?([nbrq]))?(?:ep)?$")

    private static func parseSAN(raw: String, normalized: String) -> [MoveIntent]? {
        var compact = normalized
        for junk in [" ", "+", "#", "!", "?", "-", ".", ","] { compact = compact.replacingOccurrences(of: junk, with: "") }
        // Keep the original case of the first letter: "Bc4" is a bishop, "bxc4" a pawn.
        let rawCompact = raw.filter { !" +#!?-.,".contains($0) }

        if ["oo", "00"].contains(compact) { return [MoveIntent(castle: .kingside)] }
        if ["ooo", "000"].contains(compact) { return [MoveIntent(castle: .queenside)] }

        let range = NSRange(compact.startIndex..., in: compact)
        guard let m = sanRegex.firstMatch(in: compact, range: range) else { return nil }
        func g(_ i: Int) -> String? {
            guard let r = Range(m.range(at: i), in: compact) else { return nil }
            return String(compact[r])
        }
        var intent = MoveIntent()
        if let p = g(1) { intent.piece = PieceKind(letter: Character(p)) }
        if let f = g(2) { intent.fromFile = fileIndex(Character(f)) }
        if let r = g(3) { intent.fromRank = rankIndex(Character(r)) }
        intent.isCapture = g(4) != nil
        intent.toFile = fileIndex(Character(g(5)!))
        intent.toRank = rankIndex(Character(g(6)!))
        if let pr = g(7) { intent.promotion = PieceKind(letter: Character(pr)) }
        if intent.piece == nil { intent.piece = .pawn }

        var result = [intent]
        // A leading lowercase "b" could be the b-pawn ("bxc4") rather than a bishop.
        if intent.piece == .bishop, intent.fromFile == nil, intent.fromRank == nil, rawCompact.first == "b" {
            var pawn = intent
            pawn.piece = .pawn
            pawn.fromFile = 1
            if intent.isCapture { result.insert(pawn, at: 0) } else { result.append(pawn) }
        }
        return result
    }

    static func fileIndex(_ c: Character) -> Int? {
        guard let a = c.asciiValue, a >= 97, a <= 104 else { return nil }
        return Int(a) - 97
    }

    static func rankIndex(_ c: Character) -> Int? {
        guard let a = c.asciiValue, a >= 49, a <= 56 else { return nil }
        return Int(a) - 49
    }

    // MARK: Spoken language

    /// One word's possible meanings. "Weak" readings ("to" = 2, "see" = c) only
    /// count when they make a square together with a neighbour.
    struct Token {
        var word: String
        var piece: PieceKind? = nil
        var file: (index: Int, strong: Bool)? = nil
        var rank: (index: Int, strong: Bool)? = nil
        var pawnOfFile: Int? = nil
        var isCapture = false
        var isCastle = false
        var side: CastleSide? = nil
        var isPromote = false
        var isAdvance = false
        var isFiller = false
    }

    private static func parseSpoken(_ text: String) -> [MoveIntent] {
        var s = " " + text.lowercased() + " "
        for (pattern, replacement) in phraseRewrites {
            s = s.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        // Words with no chess meaning ("um", "please", "move") are dropped so they
        // can't split a square apart ("e um 4").
        let tokens = tokenize(s).map(classify).filter { !$0.isFiller }
        guard !tokens.isEmpty else { return [] }

        if let castle = parseCastle(tokens) { return [castle] }

        var intent = MoveIntent()

        // Promotion: "e8 promote to queen", "e8 equals queen"
        var promoteAt: Int? = nil
        for (i, t) in tokens.enumerated() where t.isPromote {
            promoteAt = i
            if let p = tokens[(i + 1)...].first(where: { $0.piece != nil })?.piece { intent.promotion = p }
            break
        }
        let body = promoteAt.map { Array(tokens[..<$0]) } ?? tokens

        enum Event { case square(Int, Int), file(Int), rank(Int), piece(PieceKind), capture, advance }
        var events: [Event] = []
        var i = 0
        while i < body.count {
            let t = body[i]
            let next = i + 1 < body.count ? body[i + 1] : nil
            let prev = i > 0 ? body[i - 1] : nil
            if let pf = t.pawnOfFile {
                events.append(.piece(.pawn)); events.append(.file(pf)); i += 1; continue
            }
            // file + rank => square ("e four", "echo 4", "see tree")
            if let f = t.file, let r = next?.rank, (f.strong || r.strong || next?.file == nil) {
                // "e to e4": don't eat "to" as a rank when a real square follows.
                let afterNext = i + 2 < body.count ? body[i + 2] : nil
                let rankIsWeakConnector = !r.strong && afterNext?.file != nil
                    && (i + 3 < body.count && body[i + 3].rank != nil)
                if !rankIsWeakConnector {
                    events.append(.square(f.index, r.index)); i += 2; continue
                }
            }
            if t.isCastle { events.append(.piece(.rook)); i += 1; continue } // "castle to d1" = rook
            if let p = t.piece {
                // "e pawn" / "pawn e" handled via file events; a piece word
                // directly after a destination square on the last rank is a promotion.
                events.append(.piece(p)); i += 1; continue
            }
            if t.isCapture { events.append(.capture); i += 1; continue }
            if t.isAdvance { events.append(.advance); i += 1; continue }
            if let f = t.file {
                // Lone file letter: keep strong ones, or weak ones right after a piece
                // ("rook a to d1") or around a capture ("e takes d").
                let nearPiece = prev?.piece != nil
                let nearCapture = prev?.isCapture == true || next?.isCapture == true
                if f.strong || nearPiece || nearCapture { events.append(.file(f.index)) }
                i += 1; continue
            }
            if let r = t.rank, r.strong {
                // "b1 two d2": a number between two squares is a misheard "to".
                let afterSquare: Bool = { if case .square = events.last { return true }; return false }()
                let beforeSquare = next?.file != nil && (i + 2 < body.count && body[i + 2].rank != nil)
                if !(afterSquare && beforeSquare) { events.append(.rank(r.index)) }
                i += 1; continue
            }
            i += 1
        }

        // Advance: "king's pawn up two", "advance the e pawn two", "king pawn two"
        let hasSquare = events.contains { if case .square = $0 { return true }; return false }
        let advIdx = events.firstIndex(where: { if case .advance = $0 { return true }; return false })
        let namedPawnFile = body.contains { $0.pawnOfFile != nil }
        if !hasSquare, advIdx != nil || namedPawnFile {
            intent.pawnAdvance = 0
            if let ri = events.indices.last(where: { if case .rank(let r) = events[$0], r <= 1 { return true }; return false }) {
                if case .rank(let r) = events[ri] { intent.pawnAdvance = r + 1 }
                events.remove(at: ri)
            }
            if let a = advIdx { events.remove(at: a) }
            if intent.piece == nil { intent.piece = .pawn }
            if advIdx == nil, intent.pawnAdvance == 0 { intent.pawnAdvance = nil }
        } else if let a = advIdx {
            events.remove(at: a)
        }

        // Destination = last square; everything before it describes the moving piece.
        let lastSquare = events.lastIndex(where: { if case .square = $0 { return true }; return false })
        let captureIdx = events.firstIndex(where: { if case .capture = $0 { return true }; return false })
        intent.isCapture = captureIdx != nil

        var trailingPieces: [PieceKind] = []
        if let d = lastSquare, case .square(let f, let r) = events[d] {
            intent.toFile = f; intent.toRank = r
            for e in events[(d + 1)...] { if case .piece(let p) = e { trailingPieces.append(p) } }
        } else if let c = captureIdx {
            // "e takes d", "bishop takes knight", "knight takes on e5" handled above
            for e in events[(c + 1)...] {
                switch e {
                case .file(let f) where intent.toFile == nil: intent.toFile = f
                case .rank(let r) where intent.toRank == nil: intent.toRank = r
                case .piece(let p) where intent.capturedPiece == nil: intent.capturedPiece = p
                default: break
                }
            }
        }

        // Everything before the capture word (or the destination) describes the mover.
        let headEnd = min(captureIdx ?? events.count, lastSquare ?? events.count)
        for e in events[..<headEnd] {
            switch e {
            case .piece(let p):
                if intent.piece == nil { intent.piece = p }
            case .square(let f, let r): intent.fromFile = f; intent.fromRank = r
            case .file(let f): intent.fromFile = f
            case .rank(let r): intent.fromRank = r
            default: break
            }
        }
        // "knight takes bishop on e5": the victim was spoken after the capture word
        if let c = captureIdx, let d = lastSquare, c < d {
            for e in events[(c + 1)..<d] { if case .piece(let p) = e, intent.capturedPiece == nil { intent.capturedPiece = p } }
        }
        if intent.promotion == nil, let p = trailingPieces.first, intent.toRank == 0 || intent.toRank == 7,
           intent.piece == nil || intent.piece == .pawn, p != .pawn, p != .king {
            intent.promotion = p
            if intent.piece == nil { intent.piece = .pawn }
        }

        let hasTarget = (intent.toFile != nil && intent.toRank != nil)
            || intent.pawnAdvance != nil
            || intent.isCapture
        guard hasTarget else { return [] }

        var result = [intent]
        // "pawn to e4" with nothing else: no alternatives needed. A from-hint that came
        // from a single weak word might be noise, so also offer the move without it.
        if intent.fromFile != nil || intent.fromRank != nil, intent.toFile != nil, intent.toRank != nil {
            var loose = intent
            loose.fromFile = nil; loose.fromRank = nil
            result.append(loose)
        }
        return result
    }

    private static func parseCastle(_ tokens: [Token]) -> MoveIntent? {
        let words = tokens.map(\.word)
        let ohs = words.filter { ["o", "oh", "0", "zero", "cero", "null"].contains($0) }.count
        if ohs >= 2, ohs == words.filter({ !["and", "dash"].contains($0) }).count {
            return MoveIntent(castle: ohs >= 3 ? .queenside : .kingside)
        }
        guard let ci = tokens.firstIndex(where: \.isCastle) else { return nil }
        // "castle to e1" / "castle a1 d1" = the rook ("castle" is a common name for it)
        let rest = tokens[(ci + 1)...]
        let hasSquareAfter = zip(rest, rest.dropFirst()).contains { $0.file != nil && $1.rank?.strong == true }
        if hasSquareAfter { return nil }
        let side: CastleSide = tokens.contains { $0.side == .queenside || $0.piece == .queen } ? .queenside : .kingside
        return MoveIntent(castle: side)
    }

    // MARK: Tokens

    static func tokenize(_ s: String) -> [String] {
        var out: [String] = []
        let cleaned = s.lowercased().map { c -> Character in
            if c.isLetter || c.isNumber || c == "'" || c == "_" || c == "=" { return c }
            return " "
        }
        for w in String(cleaned).split(separator: " ") {
            var word = String(w).replacingOccurrences(of: "'", with: "")
            if word.hasPrefix("=") { out.append("="); word.removeFirst() }
            guard !word.isEmpty else { continue }
            // Split letter/digit runs: "e4" -> "e","4"; "nf3" stays for SAN only.
            if word.count >= 2, word.count <= 3, !word.hasPrefix("pf_"),
               word.contains(where: \.isNumber), word.contains(where: \.isLetter) {
                var cur = ""
                var curIsNum: Bool? = nil
                for c in word {
                    let isNum = c.isNumber
                    if let prev = curIsNum, prev != isNum { out.append(cur); cur = "" }
                    cur.append(c); curIsNum = isNum
                }
                if !cur.isEmpty { out.append(cur) }
                continue
            }
            // "1st", "4th"
            if let first = word.first, first.isNumber, word.count <= 3,
               ["st", "nd", "rd", "th"].contains(String(word.dropFirst())) {
                out.append(String(first)); continue
            }
            out.append(word)
        }
        // Split multi-digit runs that a recognizer glued together ("e 34" is rare, but "84" happens).
        return out
    }

    static func classify(_ word: String) -> Token {
        var t = Token(word: word)
        if word.hasPrefix("pf_"), let f = Int(word.dropFirst(3)) { t.pawnOfFile = f; return t }
        if word.count == 1, let c = word.first {
            if let f = fileIndex(c) { t.file = (f, true) }
            if let r = rankIndex(c) { t.rank = (r, true) }
            if c == "x" { t.isCapture = true }
            if c == "=" { t.isPromote = true }
            if word == "a" { t.file = (0, false) } // "a" is also an article
            return t
        }
        var known = apply(word, to: &t)
        if !known, !fillers.contains(word), word.count >= 4, let fuzzy = fuzzyMatch(word) {
            known = apply(fuzzy, to: &t)
            // Fuzzy hits are never trusted as strong coordinates.
            if let f = t.file { t.file = (f.index, false) }
            if let r = t.rank { t.rank = (r.index, false) }
        }
        if !known { t.isFiller = true }
        return t
    }

    @discardableResult
    private static func apply(_ word: String, to t: inout Token) -> Bool {
        var hit = false
        if let p = pieceWords[word] { t.piece = p; hit = true }
        if let f = strongFiles[word] { t.file = (f, true); hit = true }
        else if let f = weakFiles[word] { t.file = (f, false); hit = true }
        if let r = strongRanks[word] { t.rank = (r, true); hit = true }
        else if let r = weakRanks[word] { t.rank = (r, false); hit = true }
        if captureWords.contains(word) { t.isCapture = true; hit = true }
        if castleWords.contains(word) { t.isCastle = true; hit = true }
        if kingsideWords.contains(word) { t.side = .kingside; hit = true }
        if queensideWords.contains(word) { t.side = .queenside; hit = true }
        if promoteWords.contains(word) { t.isPromote = true; hit = true }
        if advanceWords.contains(word) { t.isAdvance = true; hit = true }
        return hit
    }

    // MARK: Fuzzy matching (mis-hearings, accents, typos)

    private static let fuzzyVocabulary: [String] = {
        var v = Set<String>()
        for k in pieceWords.keys where k.count >= 4 { v.insert(k) }
        for k in strongFiles.keys where k.count >= 4 { v.insert(k) }
        for k in strongRanks.keys where k.count >= 4 { v.insert(k) }
        for k in captureWords.union(castleWords).union(promoteWords) where k.count >= 4 { v.insert(k) }
        return v.sorted()
    }()

    static func fuzzyMatch(_ word: String) -> String? {
        let maxDist = word.count >= 7 ? 2 : 1
        var best: (String, Int)? = nil
        for cand in fuzzyVocabulary where abs(cand.count - word.count) <= maxDist {
            let d = levenshtein(word, cand)
            if d <= maxDist, d < (best?.1 ?? Int.max) { best = (cand, d) }
        }
        return best?.0
    }

    static func levenshtein(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&prev, &cur)
        }
        return prev[b.count]
    }

    // MARK: Vocabulary
    //
    // English, Spanish, French and German, plus homophones speech recognizers
    // commonly produce (including for Indian, British and other accents).

    /// Multi-word phrases rewritten before tokenizing. Patterns are regexes on
    /// lowercase text padded with spaces.
    static let phraseRewrites: [(String, String)] = {
        var r: [(String, String)] = [
            (" king'?s? ?side ", " kingside "), (" queen'?s? ?side ", " queenside "),
            (" castles? short ", " castle kingside "), (" castles? long ", " castle queenside "),
            (" short castles?( |$)", " castle kingside "), (" long castles?( |$)", " castle queenside "),
            (" e\\.p\\.? ", " "), (" en passant ", " "),
            (" lado del rey ", " kingside "), (" lado de la dama ", " queenside "),
        ]
        // Descriptive pawn names: "king's pawn" = e, "queen's bishop pawn" = c, ...
        let wings: [(String, Int)] = [("rook", 7), ("knight", 6), ("bishop", 5)]
        for (name, kFile) in wings {
            r.append((" kings? ?'?s? \(name)'?s? pawn ", " pf_\(kFile) "))
            r.append((" queens? ?'?s? \(name)'?s? pawn ", " pf_\(7 - kFile) "))
        }
        r.append((" kings? ?'?s? pawn ", " pf_4 "))
        r.append((" queens? ?'?s? pawn ", " pf_3 "))
        r.append((" peon (de )?(del )?rey ", " pf_4 "))
        r.append((" peon (de )?(de la )?dama ", " pf_3 "))
        // "king's knight", "queen's rook": the qualifier is just history, keep the piece.
        r.append((" (kings?|queens?) ?'?s? (rook|knight|bishop)s? ", " $2 "))
        // "<file> pawn": "e pawn", "echo pawn"
        return r
    }()

    static let pieceWords: [String: PieceKind] = {
        var m: [String: PieceKind] = [:]
        let table: [(PieceKind, [String])] = [
            (.pawn, ["pawn", "pawns", "pawne", "pon", "pond", "porn", "palm", "paun", "pahn", "paul", "pown", "prawn", "pond's", "pong", "bond",
                     "peon", "peones", "pion", "pions", "bauer", "bauern", "pedone"]),
            (.knight, ["knight", "knights", "night", "nights", "nite", "knite", "nait", "naait", "nyt", "might", "kite", "horse", "horsey", "horsie",
                       "caballo", "caballos", "cavalier", "cavaliers", "springer", "pferd", "cavallo"]),
            (.bishop, ["bishop", "bishops", "bishup", "bishap", "bishep", "bisop", "bishob", "fishop", "vishop", "bish",
                       "alfil", "alfiles", "fou", "fous", "laufer", "alfiere"]),
            (.rook, ["rook", "rooks", "rock", "rocks", "brook", "ruk", "ruck", "rouk", "roc", "rookie", "rukh",
                     "torre", "torres", "tour", "tours", "turm"]),
            (.queen, ["queen", "queens", "quinn", "quin", "kween", "quean", "kwin", "queene", "green",
                      "dama", "reina", "dame", "regina"]),
            (.king, ["king", "kings", "kink", "kin", "keen", "kim", "kinng",
                     "rey", "roi", "konig", "koenig", "re"]),
        ]
        for (p, words) in table { for w in words { m[w] = p } }
        return m
    }()

    static let strongFiles: [String: Int] = [
        "alpha": 0, "alfa": 0,
        "bravo": 1, "beta": 1,
        "charlie": 2, "charly": 2, "cee": 2,
        "delta": 3, "dee": 3,
        "echo": 4, "eko": 4, "ekko": 4,
        "foxtrot": 5, "fox": 5, "eff": 5, "efe": 5, "ef": 5,
        "golf": 6, "gee": 6, "jee": 6, "gulf": 6,
        "hotel": 7, "aitch": 7, "aych": 7, "haitch": 7, "hache": 7, "ache": 7, "ash": 7,
    ]

    static let weakFiles: [String: Int] = [
        "ay": 0, "eh": 0, "hey": 0, "aye": 0, "ah": 0, "able": 0,
        "be": 1, "bee": 1, "bea": 1, "bi": 1, "beat": 1, "me": 1, "ve": 1,
        "see": 2, "sea": 2, "si": 2, "ce": 2, "say": 2, "seat": 2, "she": 2, "cey": 2, "ci": 2,
        "the": 3, "de": 3, "di": 3, "dey": 3, "day": 3, "deep": 3, "tea": 3, "ti": 3,
        "ee": 4, "he": 4, "eat": 4, "ea": 4, "yi": 4, "ye": 4,
        "if": 5, "off": 5, "of": 5, "eph": 5,
        "ge": 6, "ji": 6, "jeez": 6, "je": 6, "g's": 6, "gi": 6, "gay": 6,
        "age": 7, "each": 7, "edge": 7, "etch": 7, "ach": 7, "hash": 7,
    ]

    static let strongRanks: [String: Int] = [
        "one": 0, "first": 0, "uno": 0, "eins": 0, "ein": 0, "une": 0,
        "two": 1, "second": 1, "dos": 1, "deux": 1, "zwei": 1,
        "three": 2, "third": 2, "tres": 2, "trois": 2, "drei": 2,
        "four": 3, "fourth": 3, "cuatro": 3, "quatre": 3, "vier": 3,
        "five": 4, "fifth": 4, "cinco": 4, "cinq": 4, "funf": 4, "fuenf": 4,
        "six": 5, "sixth": 5, "seis": 5, "sechs": 5,
        "seven": 6, "seventh": 6, "siete": 6, "sept": 6, "sieben": 6,
        "eight": 7, "eighth": 7, "ocho": 7, "huit": 7, "acht": 7,
    ]

    static let weakRanks: [String: Int] = [
        "won": 0, "wan": 0, "juan": 0, "un": 0, "on": 0, "van": 0, "one's": 0,
        "to": 1, "too": 1, "tu": 1, "do": 1, "tow": 1, "toe": 1, "due": 1,
        "tree": 2, "free": 2, "tri": 2, "thee": 2, "trees": 2, "tray": 2,
        "for": 3, "fore": 3, "fir": 3, "far": 3, "foe": 3, "fo": 3, "fow": 3, "floor": 3, "pour": 3, "fall": 3,
        "fife": 4, "fiv": 4, "fi": 4, "hive": 4, "fight": 4, "fine": 4, "file": 4,
        "sex": 5, "sicks": 5, "sics": 5, "sik": 5, "sis": 5, "sax": 5, "sits": 5, "seeks": 5,
        "sevin": 6, "seben": 6, "heaven": 6, "sevn": 6, "savan": 6,
        "ate": 7, "ait": 7, "eighty": 7, "aight": 7, "hate": 7, "et": 7, "eit": 7,
    ]

    static let captureWords: Set<String> = [
        "x", "takes", "take", "taking", "took", "captures", "capture", "capturing", "captured", "eats", "eat's", "kills", "cross",
        "come", "comes", "captura", "toma", "tomar", "prend", "prends", "mange", "schlagt", "schlaegt", "nimmt", "mangia", "cattura", "times",
    ]

    static let castleWords: Set<String> = [
        "castle", "castles", "castling", "castled", "kassel", "cassel", "castel", "castile", "hassle",
        "enroque", "enroca", "enroco", "enrocar", "roque", "rochade", "arrocco",
    ]

    static let kingsideWords: Set<String> = ["kingside", "short", "corto", "petit", "kurz", "kurze", "right", "corta"]
    static let queensideWords: Set<String> = ["queenside", "long", "largo", "grand", "lang", "lange", "left", "larga"]

    static let promoteWords: Set<String> = [
        "promote", "promotes", "promoting", "promotion", "promoted", "equals", "becomes", "=",
        "corona", "corono", "promueve", "promociona", "promocion", "coronar", "promeut", "promotion", "umwandlung", "wird",
    ]

    static let advanceWords: Set<String> = ["up", "forward", "forwards", "advance", "advances", "push", "pushes", "adelante", "avanza", "avance", "vor", "avant"]

    static let fillers: Set<String> = [
        "to", "the", "and", "move", "moves", "moving", "go", "goes", "square", "please", "my", "from", "then", "with",
        "on", "at", "in", "of", "an", "it", "its", "want", "let", "lets", "play", "put", "piece", "okay", "ok", "um", "uh",
        "sure", "now", "next", "this", "that", "there", "here", "would", "like", "will", "goes", "onto", "into", "over",
        "mueve", "muevo", "mover", "hacia", "casilla", "la", "el", "al", "en", "del", "va", "vamos", "nach", "auf", "sur", "vers",
        "make", "made", "what", "where", "when", "which", "have", "just", "think", "going", "gonna", "need", "could",
        "should", "them", "they", "than", "time", "back", "rank", "file", "one's", "where's", "position",
        "check", "mate", "checkmate", "jaque", "echec", "schach",
    ]
}
