//
//  GameController.swift
//  Blind Chess
//
//  One pipeline for every input method (voice, typing, buttons):
//  text/intent -> read board from chess.com -> resolve against legal moves ->
//  play it, or ask "which one?" -> speak the result.
//

import SwiftUI
import WebKit
import AVFoundation

@MainActor
final class GameController: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var status: String = ""
    @Published var statusIsError = false
    /// Non-empty while we're waiting for the player to pick between several pieces.
    @Published var choices: [LegalMove] = []
    @Published var lastMove: String = ""
    /// True while text-to-speech is talking (the mic ignores itself meanwhile).
    @Published var isSpeaking = false

    weak var webView: WKWebView?
    var speakResults = true

    private let synth = AVSpeechSynthesizer()
    private var busy = false

    var isAwaitingChoice: Bool { !choices.isEmpty }

    override init() {
        super.init()
        synth.delegate = self
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = true }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = self.synth.isSpeaking }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = self.synth.isSpeaking }
    }

    // MARK: Input entry points

    /// Free text from the keyboard or one speech transcript.
    func submit(text: String) {
        submit(alternatives: [text])
    }

    /// Several transcriptions of the same utterance (best first). The first one that
    /// names a legal move wins, which recovers from many recognition mistakes.
    func submit(alternatives: [String]) {
        let texts = alternatives.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !texts.isEmpty else { return }

        if isAwaitingChoice {
            for t in texts where answerChoice(t) { return }
            // Not an answer: maybe a brand-new move. Fall through.
        }
        let intents = ChessMoveParser.candidates(alternatives: texts)
        guard !intents.isEmpty else {
            status = "Didn't catch a move in “\(texts[0])”"
            statusIsError = true
            say("Sorry, I didn't catch that")
            return
        }
        submit(intents: intents)
    }

    func submit(intents: [MoveIntent]) {
        guard !busy else { return }
        guard let webView = webView else { report("Board not loaded yet", error: true); return }
        busy = true
        webView.evaluateJavaScript(ChessJSBridge.scrapeScript()) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                self.busy = false
                guard error == nil, let dict = result as? [String: Any],
                      let board = ChessMoveValidator.BoardState.from(scriptResult: dict) else {
                    self.report("Couldn't read the board", error: true)
                    return
                }
                guard let (_, resolution) = MoveResolver.resolveBest(intents, board: board) else { return }
                switch resolution {
                case .unique(let move):
                    self.play(move, isWhiteSide: board.isWhiteTurn)
                case .ambiguous(let moves):
                    self.choices = moves
                    self.pendingIsWhite = board.isWhiteTurn
                    self.report(MoveResolver.question(for: moves), error: false)
                case .none(let why):
                    self.report(why, error: true)
                }
            }
        }
    }

    /// Tapped one of the disambiguation buttons.
    func choose(_ move: LegalMove) {
        choices = []
        play(move, isWhiteSide: pendingIsWhite)
    }

    func cancelChoice() {
        choices = []
        report("Cancelled", error: false)
    }

    // MARK: Disambiguation

    private var pendingIsWhite = true

    /// Returns true if the text answered the pending "which one?" question.
    private func answerChoice(_ text: String) -> Bool {
        let lower = text.lowercased()
        if ["cancel", "never mind", "nevermind", "stop", "cancelar"].contains(where: lower.contains) {
            cancelChoice(); return true
        }
        // A full move ("knight b1 to d2") also works as an answer.
        for intent in ChessMoveParser.candidates(text) {
            let m = choices.filter { MoveResolver.matches($0, intent, white: pendingIsWhite) }
            if m.count == 1 { choose(m[0]); return true }
        }
        let hint = ChessMoveParser.parseHint(text)
        guard hint.file != nil || hint.rank != nil else { return false }
        var narrowed = MoveResolver.refine(choices, file: hint.file, rank: hint.rank)
        if narrowed.isEmpty, let f = hint.file {
            // "b" might really have been a destination-file answer for multi-target lists
            narrowed = choices.filter { $0.toFile == f }
        }
        switch narrowed.count {
        case 1: choose(narrowed[0])
        case 0: report("None of those pieces is there. " + MoveResolver.question(for: choices), error: true)
        default:
            choices = narrowed
            report(MoveResolver.question(for: narrowed), error: false)
        }
        return true
    }

    // MARK: Playing a move

    private func play(_ move: LegalMove, isWhiteSide: Bool) {
        guard let webView = webView else { report("Board not loaded yet", error: true); return }
        let js = ChessJSBridge.moveScript(from: move.fromCoordinate, to: move.toCoordinate, isWhite: isWhiteSide)
        webView.evaluateJavaScript(js) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if error == nil, let r = result as? String, r.contains("OK") {
                    self.lastMove = move.spoken
                    self.report(move.spoken, error: false)
                    if let promo = move.promotion {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                            webView.evaluateJavaScript(ChessJSBridge.promotionScript(piece: promo.letter, isWhite: isWhiteSide))
                        }
                    }
                } else {
                    self.report("Move failed on the board", error: true)
                }
            }
        }
    }

    // MARK: Feedback

    func report(_ message: String, error: Bool, speak: Bool = true) {
        status = message
        statusIsError = error
        if speak { say(message) }
    }

    func say(_ text: String) {
        guard speakResults else { return }
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        u.rate = AVSpeechUtteranceDefaultSpeechRate
        synth.speak(u)
    }
}
