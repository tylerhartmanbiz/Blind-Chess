//
//  ChessLanguageModel.swift
//  Blind Chess
//
//  Trains Apple's on-device speech recognizer on chess phrases
//  (SFCustomLanguageModelData, iOS 17+). Training happens once per language on
//  the phone, takes a few seconds, costs nothing and needs no internet.
//  After that, "knight f3" is far more likely to be heard than "night half tree".
//

import Foundation
import Speech

enum ChessLanguageModel {
    /// Bump when the templates change so phones re-train.
    static let version = "3"

    private static var configs: [String: SFSpeechLanguageModel.Configuration] = [:]
    private static var inFlight: Set<String> = []

    static func configuration(for locale: Locale) -> SFSpeechLanguageModel.Configuration? {
        configs[locale.identifier]
    }

    /// Builds (first time only) and loads the chess model for this language.
    static func prepare(for locale: Locale) async {
        let id = locale.identifier
        guard configs[id] == nil, !inFlight.contains(id) else { return }
        inFlight.insert(id)
        defer { inFlight.remove(id) }

        let fm = FileManager.default
        let dir = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ChessLM-v\(version)-\(id)", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let asset = dir.appendingPathComponent("chess.bin")
        let config = SFSpeechLanguageModel.Configuration(
            languageModel: dir.appendingPathComponent("lm"),
            vocabulary: dir.appendingPathComponent("vocab"))
        do {
            if !fm.fileExists(atPath: asset.path) {
                try await trainingData(for: locale).export(to: asset)
            }
            try await SFSpeechLanguageModel.prepareCustomLanguageModel(
                for: asset, clientIdentifier: "BlindChess.moves", configuration: config)
            configs[id] = config
            print("♟️ Chess language model ready for \(id)")
        } catch {
            print("⚠️ Chess language model unavailable for \(id): \(error.localizedDescription)")
            try? fm.removeItem(at: dir)
        }
    }

    // MARK: Training phrases

    private struct Words {
        var pieces: [String]
        var to: [String]
        var takes: [String]
        var castles: [String]
        var promote: [String]
        var descriptive: [String]
    }

    private static func words(for locale: Locale) -> Words {
        switch locale.language.languageCode?.identifier ?? "en" {
        case "es":
            return Words(pieces: ["peón", "caballo", "alfil", "torre", "dama", "reina", "rey"],
                         to: ["a", "en", "hacia"], takes: ["come", "captura", "toma", "por"],
                         castles: ["enroque corto", "enroque largo", "enroco corto", "enroco largo"],
                         promote: ["corona", "promociona a", "a dama"],
                         descriptive: ["peón del rey", "peón de la dama", "peón de rey adelante", "peón de dama dos"])
        case "fr":
            return Words(pieces: ["pion", "cavalier", "fou", "tour", "dame", "roi"],
                         to: ["en", "à", "vers"], takes: ["prend", "mange", "capture"],
                         castles: ["petit roque", "grand roque", "roque"],
                         promote: ["promotion", "devient", "dame"],
                         descriptive: ["pion du roi", "pion de la dame"])
        case "de":
            return Words(pieces: ["Bauer", "Springer", "Läufer", "Turm", "Dame", "König"],
                         to: ["nach", "auf"], takes: ["schlägt", "nimmt"],
                         castles: ["kurze Rochade", "lange Rochade", "Rochade"],
                         promote: ["wird", "Umwandlung in", "wandelt in"],
                         descriptive: ["Königsbauer", "Damenbauer"])
        default:
            return Words(pieces: ["pawn", "knight", "bishop", "rook", "queen", "king"],
                         to: ["to", "on"], takes: ["takes", "captures", "x"],
                         castles: ["castle kingside", "castle queenside", "castles short", "castles long",
                                   "short castle", "long castle", "castle", "O-O", "O-O-O"],
                         promote: ["promotes to", "equals", "promote to"],
                         descriptive: ["king's pawn up two", "king's pawn up one", "queen's pawn up two",
                                       "queen's pawn up one", "king's pawn forward", "push the e pawn",
                                       "pawn takes pawn", "knight takes bishop", "bishop takes knight",
                                       "queen takes queen", "rook takes rook", "pawn takes knight",
                                       "knight takes pawn", "bishop takes pawn", "queen takes pawn"])
        }
    }

    static func trainingData(for locale: Locale) -> SFCustomLanguageModelData {
        let w = words(for: locale)
        let files = ["a", "b", "c", "d", "e", "f", "g", "h"]
        let nato = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel"]
        let ranks = ["1", "2", "3", "4", "5", "6", "7", "8"]
        let squares = files.flatMap { f in ranks.map { f + $0 } }
        let promoPieces = Array(w.pieces[1...4])

        return SFCustomLanguageModelData(locale: locale, identifier: "BlindChess.moves", version: version) {
            SFCustomLanguageModelData.PhraseCountsFromTemplates(classes: [
                "piece": w.pieces, "file": files, "nato": nato, "rank": ranks, "square": squares,
                "to": w.to, "takes": w.takes, "castle": w.castles, "promote": w.promote,
                "promopiece": promoPieces, "descriptive": w.descriptive,
            ]) {
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<piece> <square>", count: 6000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<piece> <to> <square>", count: 6000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<piece> <file> <rank>", count: 4000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<piece> <to> <file> <rank>", count: 4000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<square>", count: 3000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<piece> <takes> <square>", count: 3000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<piece> <nato> <rank>", count: 2000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<nato> <rank>", count: 1000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<file> <takes> <square>", count: 1500)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<piece> <square> <to> <square>", count: 1500)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<piece> <file> <to> <square>", count: 1000)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<square> <promote> <promopiece>", count: 500)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<castle>", count: 1500)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<descriptive>", count: 800)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<file>", count: 300)
                SFCustomLanguageModelData.TemplatePhraseCountGenerator.Template("<rank>", count: 300)
            }
        }
    }

    /// Short hints for recognizers that can't use the trained model (online mode).
    static func contextualStrings(for locale: Locale) -> [String] {
        let w = words(for: locale)
        let files = ["A", "B", "C", "D", "E", "F", "G", "H"]
        let squares = files.flatMap { f in (1...8).map { f + "\($0)" } }
        return w.pieces + w.takes + w.castles + squares + ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel"]
    }
}
