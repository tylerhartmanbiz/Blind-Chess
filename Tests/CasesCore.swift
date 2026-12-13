import Foundation

// Positions used by the hand-written cases
let AFTER_E4_E5 = "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq -"
let CASTLE_READY = "r3k2r/pppqbppp/2np1n2/4p3/2B1P1b1/2NP1N2/PPPQBPPP/R3K2R w KQkq -"
let BLACK_CASTLE_READY = "r3k2r/pppqbppp/2np1n2/4p3/2B1P1b1/2NP1N2/PPPQBPPP/R3K2R b KQkq -"
let TWO_KNIGHTS_D2 = "rnbqkbnr/pppppppp/8/8/8/5N2/PPP1PPPP/RNBQKB1R w KQkq -"   // Nb1 and Nf3 can both reach d2
let PROMO = "8/4P1k1/8/8/8/8/6K1/8 w - -"
let EXD5 = "rnbqkbnr/ppp1pppp/8/3p4/4P3/8/PPPP1PPP/RNBQKBNR w KQkq -"
let BXC4 = "rnbqkbnr/pp1ppppp/8/8/2p5/1P6/P1PPPPPP/RNBQKBNR w KQkq -"
let EP = "rnbqkbnr/ppp2ppp/4p3/3pP3/8/8/PPPP1PPP/RNBQKBNR w KQkq d6"
let BLACK_START = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3"

func core(_ t: String, _ e: String, _ f: String = START) -> Case { Case(text: t, fen: f, expect: e, tag: "core") }
func typed(_ t: String, _ e: String, _ f: String = START) -> Case { Case(text: t, fen: f, expect: e, tag: "typed") }
func lang(_ t: String, _ e: String, _ f: String = START) -> Case { Case(text: t, fen: f, expect: e, tag: "language") }
func misheard(_ t: String, _ e: String, _ f: String = START) -> Case { Case(text: t, fen: f, expect: e, tag: "misheard") }
func descr(_ t: String, _ e: String, _ f: String = START) -> Case { Case(text: t, fen: f, expect: e, tag: "descriptive") }

let coreCases: [Case] = [
    core("pawn e4", "e2e4"), core("pawn to e4", "e2e4"), core("e4", "e2e4"), core("E4", "e2e4"),
    core("pawn e3", "e2e3"), core("knight f3", "g1f3"), core("Knight to F3", "g1f3"), core("knight c3", "b1c3"),
    core("bishop c4", "f1c4", AFTER_E4_E5), core("queen h5", "d1h5", AFTER_E4_E5), core("king e2", "e1e2", AFTER_E4_E5),
    core("pawn to d four", "d2d4"), core("e four", "e2e4"), core("knight f three", "g1f3"),
    core("bishop echo five", "none"), core("bishop bravo five", "f1b5", AFTER_E4_E5),
    core("knight foxtrot three", "g1f3"), core("pawn echo four", "e2e4"), core("delta four", "d2d4"),
    core("castle kingside", "O-O", CASTLE_READY), core("castle queenside", "O-O-O", CASTLE_READY),
    core("castle king side", "O-O", CASTLE_READY), core("castles", "O-O", CASTLE_READY),
    core("short castle", "O-O", CASTLE_READY), core("long castle", "O-O-O", CASTLE_READY),
    core("castle kingside", "O-O", BLACK_CASTLE_READY), core("castle queenside", "O-O-O", BLACK_CASTLE_READY),
    core("knight d2", "ambiguous", TWO_KNIGHTS_D2), core("knight b1 to d2", "b1d2", TWO_KNIGHTS_D2),
    core("knight from f3 to d2", "f3d2", TWO_KNIGHTS_D2), core("knight b d2", "b1d2", TWO_KNIGHTS_D2),
    core("pawn takes d5", "e4d5", EXD5), core("e takes d5", "e4d5", EXD5), core("pawn takes pawn", "e4d5", EXD5),
    core("e takes d", "e4d5", EXD5), core("pawn e8 queen", "e7e8q", PROMO), core("e8 promote to knight", "e7e8n", PROMO),
    core("pawn to e8", "e7e8q", PROMO), core("e eight equals rook", "e7e8r", PROMO),
    core("pawn takes d6", "e5d6", EP), core("e5 takes d6", "e5d6", EP),
    core("pawn e5", "e7e5", BLACK_START), core("knight f6", "g8f6", BLACK_START), core("knight c6", "b8c6", BLACK_START),
    core("pawn e5", "none"), core("queen h5", "none"), core("hello there", "none"), core("", "none"),
    core("move my knight to f3 please", "g1f3"), core("uh pawn to e4", "e2e4"), core("knight takes on e5", "none", AFTER_E4_E5),
    core("king's knight to f3", "g1f3"), core("queen's knight to c3", "b1c3"),
    core("castle to d1", "none", START),
]

let typedCases: [Case] = [
    typed("P e4", "e2e4"), typed("p e4", "e2e4"), typed("Pe4", "e2e4"), typed("e2e4", "e2e4"), typed("e2-e4", "e2e4"),
    typed("Nf3", "g1f3"), typed("nf3", "g1f3"), typed("N f3", "g1f3"), typed("Ng1-f3", "g1f3"),
    typed("Bc4", "f1c4", AFTER_E4_E5), typed("Qh5", "d1h5", AFTER_E4_E5), typed("Ke2", "e1e2", AFTER_E4_E5),
    typed("O-O", "O-O", CASTLE_READY), typed("0-0-0", "O-O-O", CASTLE_READY), typed("o-o", "O-O", CASTLE_READY),
    typed("exd5", "e4d5", EXD5), typed("bxc4", "b3c4", BXC4), typed("Nbd2", "b1d2", TWO_KNIGHTS_D2), typed("Nfd2", "f3d2", TWO_KNIGHTS_D2),
    typed("Nd2", "ambiguous", TWO_KNIGHTS_D2), typed("e8=Q", "e7e8q", PROMO), typed("e8N", "e7e8n", PROMO), typed("e8", "e7e8q", PROMO),
    typed("exd6", "e5d6", EP), typed("exd6 e.p.", "e5d6", EP), typed("Nf3+", "g1f3"), typed("e4!", "e2e4"), typed("Nc6", "b8c6", BLACK_START),
]

let languageCases: [Case] = [
    lang("peón e4", "e2e4"), lang("peon a e cuatro", "e2e4"), lang("caballo f3", "g1f3"), lang("caballo a f tres", "g1f3"),
    lang("alfil c4", "f1c4", AFTER_E4_E5), lang("dama h5", "d1h5", AFTER_E4_E5), lang("reina h cinco", "d1h5", AFTER_E4_E5),
    lang("rey e2", "e1e2", AFTER_E4_E5), lang("enroque corto", "O-O", CASTLE_READY), lang("enroque largo", "O-O-O", CASTLE_READY),
    lang("peón come d5", "e4d5", EXD5), lang("peón captura en d5", "e4d5", EXD5), lang("caballo de b1 a d2", "b1d2", TWO_KNIGHTS_D2),
    lang("cavalier f3", "g1f3"), lang("pion e4", "e2e4"), lang("fou c4", "f1c4", AFTER_E4_E5), lang("petit roque", "O-O", CASTLE_READY),
    lang("grand roque", "O-O-O", CASTLE_READY), lang("Springer f3", "g1f3"), lang("Bauer e4", "e2e4"), lang("Läufer c4", "f1c4", AFTER_E4_E5),
    lang("Dame h5", "d1h5", AFTER_E4_E5), lang("kurze Rochade", "O-O", CASTLE_READY), lang("lange Rochade", "O-O-O", CASTLE_READY),
    lang("Springer f drei", "g1f3"), lang("peon del rey adelante dos", "e2e4"),
]

let misheardCases: [Case] = [
    misheard("night f3", "g1f3"), misheard("nite to f3", "g1f3"), misheard("porn e4", "e2e4"), misheard("pond e4", "e2e4"),
    misheard("pawn e for", "e2e4"), misheard("pawn he for", "e2e4"), misheard("pawn to the four", "d2d4"), misheard("knight see tree", "b1c3"),
    misheard("night sea three", "b1c3"), misheard("bishop see for", "f1c4", AFTER_E4_E5), misheard("queen age five", "d1h5", AFTER_E4_E5),
    misheard("queen each five", "d1h5", AFTER_E4_E5), misheard("rock a3", "a1a3", "8/8/8/8/8/8/1PPPPPPP/R3K2k w - -"),
    misheard("bishup c4", "f1c4", AFTER_E4_E5), misheard("bisop c4", "f1c4", AFTER_E4_E5), misheard("kween h5", "d1h5", AFTER_E4_E5),
    misheard("knigt f3", "g1f3"), misheard("pawn e fore", "e2e4"), misheard("pawn d tree", "d2d3"), misheard("pawn tu e4", "e2e4"),
    misheard("castel king side", "O-O", CASTLE_READY), misheard("cassel queenside", "O-O-O", CASTLE_READY),
    misheard("night of three", "g1f3"), misheard("knight if three", "g1f3"), misheard("pawn e sex", "none"),
    misheard("bishop be five", "f1b5", AFTER_E4_E5), misheard("bishop bee 5", "f1b5", AFTER_E4_E5), misheard("pawn eat four", "e2e4"),
    misheard("knight jeez three", "none"), misheard("pawn gee four", "g2g4"), misheard("pond h four", "h2h4"), misheard("pawn age 4", "h2h4"),
    misheard("knight a tree", "b1a3"), misheard("pawn a for", "a2a4"),
]

let descriptiveCases: [Case] = [
    descr("king's pawn up two", "e2e4"), descr("king's pawn up one", "e2e3"), descr("king's pawn forward", "e2e3"),
    descr("queen's pawn up two", "d2d4"), descr("queen's bishop pawn forward two", "c2c4"), descr("king's knight pawn up one", "g2g3"),
    descr("e pawn up two", "e2e4"), descr("advance the king's pawn two", "e2e4"), descr("push the d pawn", "d2d3"),
    descr("king pawn two", "e2e4"), descr("queens pawn to d4", "d2d4"), descr("bishop takes knight", "b5c6",
        "r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R w KQkq -"),
    descr("knight takes pawn", "f3e5", "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq -"),
    descr("pawn takes", "e4d5", EXD5),
]

var allCases: [Case] { coreCases + typedCases + languageCases + misheardCases + descriptiveCases + generatedCases }

func validatorChecks(_ failures: inout [String]) {
    let perft: [(String, Int)] = [
        (START, 20), (BLACK_START, 20),
        ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq -", 48),
        ("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - -", 14),
        ("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq -", 6),
        ("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ -", 41), // 44 counting each promotion piece
    ]
    for (fen, n) in perft {
        let got = MoveResolver.legalMoves(board(fen)).count
        if got != n { failures.append("[validator] \(fen): \(got) legal moves, expected \(n)") }
    }
}
