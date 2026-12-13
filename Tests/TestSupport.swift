import Foundation

/// Builds a BoardState from FEN (only placement, side to move, castling, en passant are used).
func board(_ fen: String) -> ChessMoveValidator.BoardState {
    let parts = fen.split(separator: " ").map(String.init)
    var rows: [[String]] = []
    for rowStr in parts[0].split(separator: "/") {
        var row: [String] = []
        for c in rowStr {
            if let n = c.wholeNumberValue { row += Array(repeating: "", count: n) } else { row.append(String(c)) }
        }
        rows.append(row)
    }
    let white = parts.count < 2 || parts[1] == "w"
    let castling = parts.count > 2 ? parts[2] : "KQkq"
    let ep = parts.count > 3 && parts[3] != "-" ? parts[3] : nil
    return ChessMoveValidator.BoardState(board: rows, isWhiteTurn: white,
        canWhiteCastleKingside: castling.contains("K"), canWhiteCastleQueenside: castling.contains("Q"),
        canBlackCastleKingside: castling.contains("k"), canBlackCastleQueenside: castling.contains("q"),
        enPassantTarget: ep)
}

let START = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -"

struct Case {
    let text: String
    let fen: String
    /// Expected result: "e2e4", "e7e8q", "O-O", "ambiguous", or "none".
    let expect: String
    let tag: String
}

enum Outcome { case pass, fail(String) }

func outcome(_ c: Case) -> Outcome {
    let b = board(c.fen)
    let intents = ChessMoveParser.candidates(c.text)
    guard let (_, res) = MoveResolver.resolveBest(intents, board: b) else {
        return c.expect == "none" ? .pass : .fail("no parse")
    }
    let got: String
    switch res {
    case .unique(let m):
        if m.isCastle { got = m.toFile == 6 ? "O-O" : "O-O-O" }
        else { got = m.fromSquare + m.toSquare + (m.promotion.map { String($0.letter).lowercased() } ?? "") }
    case .ambiguous: got = "ambiguous"
    case .none: got = "none"
    }
    if got == c.expect { return .pass }
    return .fail("got \(got) via \(intents)")
}
