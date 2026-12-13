//
//  SpeechSettings.swift
//  Blind Chess
//
//  User-selectable voice options. Every option is free: Apple's on-device
//  recognizer (offline) or Apple's server recognizer (online).
//

import Foundation

enum RecognitionMode: String, CaseIterable, Identifiable {
    case onDevice, online
    var id: String { rawValue }
    var title: String {
        switch self {
        case .onDevice: return "On-device (offline)"
        case .online: return "Apple online"
        }
    }
    var detail: String {
        switch self {
        case .onDevice: return "Works without internet. Uses the chess-trained language model."
        case .online: return "Needs internet. Sometimes better with strong accents or noise. Still free."
        }
    }
}

struct SpeechLanguage: Identifiable, Hashable {
    let id: String      // BCP-47, e.g. "en-IN"
    let name: String

    static let all: [SpeechLanguage] = [
        .init(id: "en-US", name: "English (US)"),
        .init(id: "en-GB", name: "English (UK)"),
        .init(id: "en-IN", name: "English (India)"),
        .init(id: "en-AU", name: "English (Australia)"),
        .init(id: "en-CA", name: "English (Canada)"),
        .init(id: "en-IE", name: "English (Ireland)"),
        .init(id: "en-ZA", name: "English (South Africa)"),
        .init(id: "en-SG", name: "English (Singapore)"),
        .init(id: "es-ES", name: "Español (España)"),
        .init(id: "es-MX", name: "Español (México)"),
        .init(id: "es-US", name: "Español (EE. UU.)"),
        .init(id: "fr-FR", name: "Français"),
        .init(id: "de-DE", name: "Deutsch"),
    ]
}

enum SpeechSettingsKey {
    static let mode = "speech.mode"
    static let language = "speech.language"
    static let pause = "speech.pauseSeconds"
    static let chessModel = "speech.useChessModel"
    static let speakResults = "feedback.speak"
}

struct SpeechSettings {
    var mode: RecognitionMode
    var languageID: String
    var pauseSeconds: Double
    var useChessModel: Bool

    var locale: Locale { Locale(identifier: languageID) }

    static var current: SpeechSettings {
        let d = UserDefaults.standard
        return SpeechSettings(
            mode: RecognitionMode(rawValue: d.string(forKey: SpeechSettingsKey.mode) ?? "") ?? .onDevice,
            languageID: d.string(forKey: SpeechSettingsKey.language) ?? defaultLanguageID,
            pauseSeconds: d.object(forKey: SpeechSettingsKey.pause) as? Double ?? 0.9,
            useChessModel: d.object(forKey: SpeechSettingsKey.chessModel) as? Bool ?? true)
    }

    /// The phone's language if we list it, else US English.
    static var defaultLanguageID: String {
        let id = Locale.current.identifier.replacingOccurrences(of: "_", with: "-")
        if SpeechLanguage.all.contains(where: { $0.id == id }) { return id }
        let lang = Locale.current.language.languageCode?.identifier ?? "en"
        return SpeechLanguage.all.first(where: { $0.id.hasPrefix(lang + "-") })?.id ?? "en-US"
    }
}
