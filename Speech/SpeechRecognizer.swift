//
//  SpeechRecognizer.swift
//  Blind Chess
//
//  Listens continuously. When the speaker pauses, the recognizer's n-best
//  transcriptions of that phrase are handed to `onUtterance` once, and a fresh
//  recognition task starts for the next move. Mic results are ignored while the
//  app itself is talking, so spoken confirmations are never parsed as moves.
//

import Foundation
import Speech
import AVFoundation

/// Thread-safe holder for the current request, written on the main actor and read
/// on the audio thread.
nonisolated final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _request: SFSpeechAudioBufferRecognitionRequest?
    var request: SFSpeechAudioBufferRecognitionRequest? {
        get { lock.lock(); defer { lock.unlock() }; return _request }
        set { lock.lock(); _request = newValue; lock.unlock() }
    }
}

@MainActor
final class SpeechRecognizer: ObservableObject {
    @Published var recognizedText: String = ""
    @Published var isRecording: Bool = false
    /// e.g. "On-device · chess model · English (India)"
    @Published var engineDescription: String = ""
    @Published var errorMessage: String? = nil

    /// Called once per spoken phrase with its alternative transcriptions, best first.
    var onUtterance: (([String]) -> Void)?

    private var recognizer: SFSpeechRecognizer?
    private let box = RequestBox()
    private var task: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    private var pauseTimer: Task<Void, Never>?
    private var alternatives: [String] = []
    private var generation = 0
    private var suppressed = false
    private var settings = SpeechSettings.current
    private var failures = 0
    private var taskStarted = Date()

    // MARK: Permissions & preparation

    func requestAuthorization() {
        SFSpeechRecognizer.requestAuthorization { status in
            if status != .authorized { print("❌ Speech recognition not authorized: \(status.rawValue)") }
        }
        AVAudioApplication.requestRecordPermission { granted in
            if !granted { print("❌ Microphone permission denied") }
        }
        prepareModel()
    }

    /// Trains/loads the chess language model in the background (first run per language).
    func prepareModel() {
        let s = SpeechSettings.current
        guard s.useChessModel else { return }
        Task { await ChessLanguageModel.prepare(for: s.locale) }
    }

    // MARK: Recording

    func startRecording() {
        stopRecording()
        settings = SpeechSettings.current
        recognizer = SFSpeechRecognizer(locale: settings.locale) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let recognizer else {
            errorMessage = "Speech recognition isn't available for this language."
            return
        }
        failures = 0
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.makeTap(box))
            audioEngine.prepare()
            try audioEngine.start()

            isRecording = true
            errorMessage = nil
            startTask()
        } catch {
            errorMessage = "Couldn't start the microphone: \(error.localizedDescription)"
            stopRecording()
        }
    }

    func stopRecording() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        endTask()
        isRecording = false
        recognizedText = ""
    }

    /// Mute recognition while the app is speaking (TTS), then resume.
    func setSuppressed(_ value: Bool) {
        guard value != suppressed else { return }
        suppressed = value
        guard isRecording else { return }
        if value {
            endTask()
        } else {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 250_000_000) // let the speaker's tail die out
                if self.isRecording, !self.suppressed { self.startTask() }
            }
        }
    }

    // MARK: Recognition tasks

    private func startTask() {
        guard let recognizer else { return }
        endTask()
        generation += 1
        let gen = generation

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = false

        var parts: [String] = []
        if settings.mode == .onDevice, recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
            parts.append("On-device")
            if settings.useChessModel, let lm = ChessLanguageModel.configuration(for: settings.locale) {
                request.customizedLanguageModel = lm
                parts.append("chess model")
            } else {
                request.contextualStrings = ChessLanguageModel.contextualStrings(for: settings.locale)
                if settings.useChessModel { parts.append("chess model loading…") }
            }
        } else {
            request.requiresOnDeviceRecognition = false
            request.contextualStrings = ChessLanguageModel.contextualStrings(for: settings.locale)
            parts.append(settings.mode == .onDevice ? "Online (offline not supported for this language)" : "Apple online")
        }
        parts.append(SpeechLanguage.all.first { $0.id == settings.languageID }?.name ?? settings.languageID)
        engineDescription = parts.joined(separator: " · ")

        box.request = request
        alternatives = []
        taskStarted = Date()
        task = recognizer.recognitionTask(with: request, resultHandler: Self.makeHandler { [weak self] texts, isFinal, error in
            guard let self, gen == self.generation else { return }
            if let texts, !texts.isEmpty, !self.suppressed {
                self.failures = 0
                self.alternatives = texts
                self.recognizedText = texts[0]
                if isFinal { self.finishUtterance() } else { self.restartPauseTimer() }
            }
            if let error, self.isRecording, !self.suppressed {
                // Tasks end after ~1 minute or a long silence; start another, but give up
                // (and say why) if it keeps failing, e.g. online mode with no internet.
                print("ℹ️ Recognition ended: \(error)")
                // A task that ran a while and ended on silence is normal, not a failure.
                if Date().timeIntervalSince(self.taskStarted) > 5 { self.failures = 0 } else { self.failures += 1 }
                if self.failures > 4 {
                    self.errorMessage = "Speech recognition keeps failing (\(error)). Check Settings or your connection."
                    self.stopRecording()
                    return
                }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    if self.isRecording, !self.suppressed, gen == self.generation { self.startTask() }
                }
            }
        })
    }

    private func endTask() {
        pauseTimer?.cancel()
        pauseTimer = nil
        generation += 1
        box.request?.endAudio()
        box.request = nil
        task?.cancel()
        task = nil
        alternatives = []
    }

    private func restartPauseTimer() {
        pauseTimer?.cancel()
        let delay = UInt64(max(0.4, settings.pauseSeconds) * 1_000_000_000)
        pauseTimer = Task { @MainActor in
            do { try await Task.sleep(nanoseconds: delay) } catch { return }
            self.finishUtterance()
        }
    }

    /// The speaker paused: deliver this phrase and listen fresh for the next one.
    private func finishUtterance() {
        let texts = alternatives
        guard !texts.isEmpty else { return }
        startTask() // clears alternatives and the recognizer's running transcript
        onUtterance?(texts)
    }

    // MARK: Off-main-thread closures

    nonisolated private static func makeTap(_ box: RequestBox) -> AVAudioNodeTapBlock {
        return { buffer, _ in box.request?.append(buffer) }
    }

    nonisolated private static func makeHandler(
        _ handler: @escaping @MainActor ([String]?, Bool, String?) -> Void
    ) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        return { result, error in
            var texts: [String]? = nil
            var isFinal = false
            if let result {
                var list = [result.bestTranscription.formattedString]
                for t in result.transcriptions.prefix(6) where !list.contains(t.formattedString) {
                    list.append(t.formattedString)
                }
                texts = list
                isFinal = result.isFinal
            }
            let message = error.map { "\($0.localizedDescription)" }
            let finalTexts = texts, finalFlag = isFinal
            Task { @MainActor in handler(finalTexts, finalFlag, message) }
        }
    }
}
