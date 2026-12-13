//
//  MoveResolver.swift
//  Blind Chess
//
//  Matches what the player asked for (MoveIntent) against the legal moves in the
//  current position. Pure Foundation so it is unit-tested off-device.
//

import Foundation

struct LegalMove: Equatable, CustomStringConvertible {
    let piece: PieceKind
    let fromFile: Int, fromRank: Int
    let toFile: Int, toRank: Int
    let captured: PieceKind?
    var promotion: PieceKind? = nil

    var isCastle: Bool { piece == .king && abs(toFile - fromFile) == 2 }
    var fromSquare: String { MoveIntent.square(fromFile, fromRank) }
    var toSquare: String { MoveIntent.square(toFile, toRank) }
    /// The "xy" numeric format ChessMoveValidator / ChessJSBridge use (e4 = "54").
    var fromCoordinate: String { "\(fromFile + 1)\(fromRank + 1)" }
    var toCoordinate: String { "\(toFile + 1)\(toRank + 1)" }

    var description: String { "\(piece.letter)\(fromSquare)\(captured == nil ? "-" : "x")\(toSquare)" }

    /// Plain-English description, suitable for text-to-speech.
    var spoken: String {
        if isCastle { return toFile == 6 ? "Castle kingside" : "Castle queenside" }
        var s = "\(piece.rawValue) \(fromSquare.uppercased()) "
        s += captured.map { "takes \($0.rawValue.lowercased()) on " } ?? "to "
        s += toSquare.uppercased()
        if let p = promotion { s += ", promotes to \(p.rawValue.lowercased())" }
        return s
    }
}

enum MoveResolution {
    case unique(LegalMove)
    case ambiguous([LegalMove])
    case none(String)
}

struct MoveResolver {

    typealias Board = ChessMoveValidator.BoardState

    /// All legal moves for the side to move (BoardState.isWhiteTurn).
    static func legalMoves(_ board: Board) -> [LegalMove] {
        var moves: [LegalMove] = []
        for row in 0..<8 {
            for col in 0..<8 {
                guard let ch = board.pieceAt(row: row, col: col), board.isOwnPiece(row: row, col: col),
                      let kind = PieceKind(letter: Character(ch)) else { continue }
                let fromRank = 7 - row
                for tRank in 0..<8 {
                    for tFile in 0..<8 where !(tFile == col && tRank == fromRank) {
                        guard quickReach(kind, col, fromRank, tFile, tRank, white: board.isWhiteTurn) else { continue }
                        let res = ChessMoveValidator.validateMove(
                            from: "\(col + 1)\(fromRank + 1)", to: "\(tFile + 1)\(tRank + 1)", boardState: board)
                        guard res.isValid else { continue }
                        var captured: PieceKind? = nil
                        if let t = board.pieceAt(row: 7 - tRank, col: tFile) { captured = PieceKind(letter: Character(t)) }
                        else if kind == .pawn, tFile != col { captured = .pawn } // en passant
                        moves.append(LegalMove(piece: kind, fromFile: col, fromRank: fromRank,
                                               toFile: tFile, toRank: tRank, captured: captured))
                    }
                }
            }
        }
        return moves
    }

    /// Cheap geometric pre-filter so we only run full validation on plausible squares.
    private static func quickReach(_ k: PieceKind, _ ff: Int, _ fr: Int, _ tf: Int, _ tr: Int, white: Bool) -> Bool {
        let df = abs(tf - ff), dr = abs(tr - fr)
        switch k {
        case .pawn:
            let dir = white ? 1 : -1
            return (tr - fr == dir && df <= 1) || (tr - fr == 2 * dir && df == 0)
        case .knight: return (df == 1 && dr == 2) || (df == 2 && dr == 1)
        case .bishop: return df == dr
        case .rook: return df == 0 || dr == 0
        case .queen: return df == dr || df == 0 || dr == 0
        case .king: return (df <= 1 && dr <= 1) || (dr == 0 && df == 2)
        }
    }

    static func matches(_ m: LegalMove, _ i: MoveIntent, white: Bool) -> Bool {
        if let c = i.castle {
            return m.isCastle && (c == .kingside ? m.toFile == 6 : m.toFile == 2)
        }
        if let p = i.piece, p != m.piece {
            // "King to g1" from e1 is castling, which is a king move anyway.
            return false
        }
        if let f = i.fromFile, f != m.fromFile { return false }
        if let r = i.fromRank, r != m.fromRank { return false }
        if let f = i.toFile, f != m.toFile { return false }
        if let r = i.toRank, r != m.toRank { return false }
        if i.isCapture, m.captured == nil { return false }
        if let cp = i.capturedPiece, cp != m.captured { return false }
        if let a = i.pawnAdvance {
            guard m.piece == .pawn, m.fromFile == m.toFile else { return false }
            let dist = abs(m.toRank - m.fromRank)
            if a > 0, dist != a { return false }
        }
        return true
    }

    static func resolve(_ intent: MoveIntent, board: Board, legal: [LegalMove]? = nil) -> MoveResolution {
        let legal = legal ?? legalMoves(board)
        let white = board.isWhiteTurn
        var found = legal.filter { matches($0, intent, white: white) }

        // No piece named: prefer pawn moves (as in algebraic notation), then any piece.
        if intent.piece == nil, intent.castle == nil {
            let pawns = found.filter { $0.piece == .pawn }
            if !pawns.isEmpty { found = pawns }
        }
        // "pawn up" without a distance: prefer the one-square push.
        if intent.pawnAdvance == 0 {
            let singles = found.filter { abs($0.toRank - $0.fromRank) == 1 }
            if !singles.isEmpty { found = singles }
        }

        found = found.map { m in
            var m = m
            if m.piece == .pawn, m.toRank == 0 || m.toRank == 7 { m.promotion = intent.promotion ?? .queen }
            return m
        }

        switch found.count {
        case 0: return .none(explainFailure(intent, legal: legal))
        case 1: return .unique(found[0])
        default: return .ambiguous(found)
        }
    }

    /// Tries each interpretation in order; returns the first that names exactly one
    /// legal move, else the first ambiguous one, else the first failure.
    static func resolveBest(_ intents: [MoveIntent], board: Board) -> (MoveIntent, MoveResolution)? {
        guard !intents.isEmpty else { return nil }
        let legal = legalMoves(board)
        var firstAmbiguous: (MoveIntent, MoveResolution)? = nil
        var firstFailure: (MoveIntent, MoveResolution)? = nil
        for i in intents {
            let r = resolve(i, board: board, legal: legal)
            switch r {
            case .unique: return (i, r)
            case .ambiguous: if firstAmbiguous == nil { firstAmbiguous = (i, r) }
            case .none: if firstFailure == nil { firstFailure = (i, r) }
            }
        }
        return firstAmbiguous ?? firstFailure
    }

    /// Narrow an ambiguous list using a "which one?" answer.
    static func refine(_ moves: [LegalMove], file: Int?, rank: Int?) -> [LegalMove] {
        moves.filter { m in (file == nil || m.fromFile == file) && (rank == nil || m.fromRank == rank) }
    }

    /// A short question listing the options, e.g. "Two knights can go to D2: from B1 or F3. Which one?"
    static func question(for moves: [LegalMove]) -> String {
        let names = Set(moves.map(\.piece))
        let noun = names.count == 1 ? names.first!.rawValue.lowercased() : "piece"
        let target = Set(moves.map(\.toSquare))
        let froms = moves.map { $0.fromSquare.uppercased() }.joined(separator: " or ")
        let count = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight"]
        let n = moves.count < count.count ? count[moves.count].capitalized : "\(moves.count)"
        if target.count == 1 {
            return "\(n) \(noun)s can go to \(target.first!.uppercased()): from \(froms). Which one?"
        }
        return "Did you mean " + moves.map(\.spoken).joined(separator: ", or ") + "?"
    }

    private static func explainFailure(_ i: MoveIntent, legal: [LegalMove]) -> String {
        if let c = i.castle { return c == .kingside ? "You can't castle kingside right now." : "You can't castle queenside right now." }
        let pieceName = i.piece?.rawValue.lowercased() ?? "piece"
        if let f = i.toFile, let r = i.toRank {
            return "No \(pieceName) can move to \(MoveIntent.square(f, r).uppercased())."
        }
        return "No legal \(pieceName) move matches that."
    }
}
