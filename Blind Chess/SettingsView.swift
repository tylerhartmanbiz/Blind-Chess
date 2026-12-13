//
//  SettingsView.swift
//  Blind Chess
//

import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SpeechSettingsKey.mode) private var modeRaw = RecognitionMode.onDevice.rawValue
    @AppStorage(SpeechSettingsKey.language) private var languageID = SpeechSettings.defaultLanguageID
    @AppStorage(SpeechSettingsKey.pause) private var pauseSeconds = 0.9
    @AppStorage(SpeechSettingsKey.chessModel) private var useChessModel = true
    @AppStorage(SpeechSettingsKey.speakResults) private var speakResults = true

    private var mode: RecognitionMode { RecognitionMode(rawValue: modeRaw) ?? .onDevice }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Recognition", selection: $modeRaw) {
                        ForEach(RecognitionMode.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Speech engine (always free)")
                } footer: {
                    Text(mode.detail)
                }

                Section {
                    Picker("Language / accent", selection: $languageID) {
                        ForEach(SpeechLanguage.all) { Text($0.name).tag($0.id) }
                    }
                } footer: {
                    Text("Pick the closest accent: e.g. English (India) recognizes Indian-accented English much better than English (US). Spanish, French and German move words are understood too.")
                }

                Section {
                    Toggle("Chess-trained voice model", isOn: $useChessModel)
                } footer: {
                    Text("Teaches the on-device recognizer chess phrases (\"knight f3\", \"bishop takes e5\", \"castle kingside\"). Built once on your phone, a few seconds, no internet.")
                }

                Section {
                    VStack(alignment: .leading) {
                        Text("Pause before a move is sent: \(pauseSeconds, specifier: "%.1f") s")
                        Slider(value: $pauseSeconds, in: 0.5...2.5, step: 0.1)
                            .accessibilityLabel("Pause length")
                    }
                } footer: {
                    Text("Raise this if moves get sent before you finish speaking.")
                }

                Section {
                    Toggle("Speak moves and questions aloud", isOn: $speakResults)
                }

                Section("What you can say") {
                    Text("“e4”, “pawn e4”, “knight to f3”, “bishop echo five”, “queen takes d5”, “e takes d5”, “knight b1 to d2”, “castle kingside”, “e8 promote to knight”, “king's pawn up two”, “caballo f3”, “enroque corto”.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onChange(of: languageID) { _, _ in prepareModel() }
            .onChange(of: useChessModel) { _, _ in prepareModel() }
        }
    }

    private func prepareModel() {
        let s = SpeechSettings.current
        guard s.useChessModel else { return }
        Task { await ChessLanguageModel.prepare(for: s.locale) }
    }
}
