//
//  ContentView.swift
//  Blind Chess
//
//  Created by Tyler Hartman on 8/13/26.
//

import SwiftUI
import WebKit

enum InputMode: String, CaseIterable, Identifiable {
    case voice = "Voice", buttons = "Buttons", keyboard = "Type"
    var id: String { rawValue }
}

struct ContentView: View {
    @StateObject private var game = GameController()
    @AppStorage("input.mode") private var inputModeRaw = InputMode.voice.rawValue
    @AppStorage(SpeechSettingsKey.speakResults) private var isTTSEnabled = true
    @State private var isBoardVisible = true
    @State private var webView: WKWebView? = nil
    @State private var showSettings = false

    private var inputMode: Binding<InputMode> {
        Binding(get: { InputMode(rawValue: inputModeRaw) ?? .voice }, set: { inputModeRaw = $0.rawValue })
    }

    var body: some View {
        GeometryReader { geometry in
            // The web view is never removed (that would reload chess.com and lose the
            // game); when the board is hidden the controls simply cover it.
            ZStack(alignment: .top) {
                ChessBoardWindow(webView: $webView)
                    .frame(height: geometry.size.height * 0.6)
                    .accessibilityHidden(!isBoardVisible)

                VStack(spacing: 0) {
                    if isBoardVisible {
                        Color.clear
                            .frame(height: geometry.size.height * 0.6)
                            .allowsHitTesting(false)
                    }
                    ControlWindow(
                        game: game,
                        inputMode: inputMode,
                        isTTSEnabled: $isTTSEnabled,
                        isBoardVisible: $isBoardVisible,
                        showSettings: $showSettings
                    )
                }
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onChange(of: webView) { _, newValue in game.webView = newValue }
        .onChange(of: isTTSEnabled) { _, newValue in game.speakResults = newValue }
        .onAppear { game.speakResults = isTTSEnabled }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }
}

// MARK: - Chess Board Window
struct ChessBoardWindow: View {
    @Binding var webView: WKWebView?

    var body: some View {
        if let url = URL(string: "https://www.chess.com/play/computer") {
            WebView(url: url, webView: $webView)
                .ignoresSafeArea(edges: .all)
        } else {
            Color.black
                .overlay(Text("Unable to load chess board").foregroundColor(.white))
        }
    }
}

// MARK: - Control Window
struct ControlWindow: View {
    @ObservedObject var game: GameController
    @Binding var inputMode: InputMode
    @Binding var isTTSEnabled: Bool
    @Binding var isBoardVisible: Bool
    @Binding var showSettings: Bool

    var body: some View {
        ZStack {
            Color(white: 0.15)

            VStack(spacing: 8) {
                HStack(spacing: 28) {
                    TTSToggle(isTTSEnabled: $isTTSEnabled).frame(width: 30, height: 30)
                    BoardVisibilityToggle(isBoardVisible: $isBoardVisible).frame(width: 30, height: 30)
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape.fill").font(.system(size: 24)).foregroundColor(.white)
                    }
                    .frame(width: 30, height: 30)
                    .accessibilityLabel("Settings")
                }
                .padding(.top, isBoardVisible ? 12 : 60)

                Picker("Input", selection: $inputMode) {
                    ForEach(InputMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .accessibilityLabel("Input method")

                StatusView(game: game)

                if game.isAwaitingChoice {
                    ChoicesView(game: game)
                }

                switch inputMode {
                case .voice: VoiceModeView(game: game)
                case .buttons: ButtonModeView(game: game)
                case .keyboard: KeyboardModeView(game: game)
                }
            }
        }
    }
}

// MARK: - Status & Choices
struct StatusView: View {
    @ObservedObject var game: GameController

    var body: some View {
        if !game.status.isEmpty {
            Text(game.status)
                .font(.subheadline)
                .foregroundColor(game.statusIsError ? .red : .green)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

struct ChoicesView: View {
    @ObservedObject var game: GameController

    var body: some View {
        VStack(spacing: 8) {
            ForEach(game.choices, id: \.description) { move in
                Button { game.choose(move) } label: {
                    HStack(spacing: 10) {
                        Text(ChessPieceType(rawValue: move.piece.rawValue)?.symbol ?? "")
                            .font(.system(size: 24))
                        Text(move.spoken).font(.system(size: 17)).fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Color.white)
                    .foregroundColor(.black)
                    .cornerRadius(10)
                }
                .accessibilityLabel(move.spoken)
            }
            Button("Cancel") { game.cancelChoice() }
                .foregroundColor(.gray)
        }
        .padding(.horizontal, 20)
    }
}

// MARK: - Voice Mode
struct VoiceModeView: View {
    @ObservedObject var game: GameController
    @StateObject private var speech = SpeechRecognizer()

    var body: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            Button {
                if speech.isRecording { speech.stopRecording() } else { speech.startRecording() }
            } label: {
                ZStack {
                    Circle()
                        .fill(speech.isRecording ? Color.red : Color.blue)
                        .frame(width: 110, height: 110)
                        .shadow(radius: 10)
                    Image(systemName: "mic.fill")
                        .font(.system(size: 46))
                        .foregroundColor(.white)
                }
            }
            .accessibilityLabel(speech.isRecording ? "Listening. Double tap to stop." : "Start listening")

            Text(speech.recognizedText.isEmpty
                 ? (speech.isRecording ? "Listening… say a move, then pause" : "Tap to speak")
                 : speech.recognizedText)
                .font(.headline)
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)

            if let err = speech.errorMessage {
                Text(err).font(.caption).foregroundColor(.orange).padding(.horizontal, 20)
            } else if speech.isRecording {
                Text(speech.engineDescription).font(.caption2).foregroundColor(.gray)
            }
            Spacer(minLength: 0)
        }
        .onAppear {
            speech.requestAuthorization()
            speech.onUtterance = { alternatives in game.submit(alternatives: alternatives) }
        }
        .onDisappear { speech.stopRecording() }
        .onChange(of: game.isSpeaking) { _, speaking in speech.setSuppressed(speaking) }
    }
}

// MARK: - Keyboard Mode
struct KeyboardModeView: View {
    @ObservedObject var game: GameController
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 12) {
            TextField("e4, Nf3, P e4, O-O, knight to f3…", text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($focused)
                .padding(12)
                .background(Color.white)
                .foregroundColor(.black)
                .cornerRadius(10)
                .padding(.horizontal, 20)
                .onSubmit(send)
                .accessibilityLabel("Type a move")

            Button(action: send) {
                Text("Move")
                    .font(.system(size: 20)).fontWeight(.bold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(text.isEmpty ? Color.gray : Color(red: 0.506, green: 0.714, blue: 0.298))
                    .cornerRadius(12)
            }
            .disabled(text.isEmpty)
            .padding(.horizontal, 20)

            Text("Algebraic (Nf3, exd5, e8=Q), “P e4”, or plain words all work.")
                .font(.caption).foregroundColor(.gray)
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .onAppear { focused = true }
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        game.submit(text: t)
        text = ""
        focused = true
    }
}

// MARK: - Button Mode
struct ButtonModeView: View {
    @ObservedObject var game: GameController
    @State private var selectedPiece: ChessPieceType? = nil
    @State private var selectedFile: String? = nil
    @State private var selectedRank: Int? = nil

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(ChessPieceType.allCases, id: \.self) { piece in
                    PieceSelectionButton(piece: piece, isSelected: selectedPiece == piece) {
                        selectedPiece = (selectedPiece == piece) ? nil : piece
                    }
                }
            }
            .padding(.top, 6)

            HStack(spacing: 7) {
                ForEach(["A", "B", "C", "D", "E", "F", "G", "H"], id: \.self) { file in
                    FileRankButton(label: file, isSelected: selectedFile == file) { selectedFile = file }
                }
            }
            HStack(spacing: 7) {
                ForEach(1...8, id: \.self) { rank in
                    FileRankButton(label: "\(rank)", isSelected: selectedRank == rank) { selectedRank = rank }
                }
            }

            HStack(spacing: 10) {
                Button { game.submit(intents: [MoveIntent(castle: .kingside)]); clear() } label: {
                    Text("O-O").fontWeight(.bold).frame(maxWidth: .infinity).frame(height: 40)
                        .background(Color.white).foregroundColor(.black).cornerRadius(8)
                }
                .accessibilityLabel("Castle kingside")
                Button { game.submit(intents: [MoveIntent(castle: .queenside)]); clear() } label: {
                    Text("O-O-O").fontWeight(.bold).frame(maxWidth: .infinity).frame(height: 40)
                        .background(Color.white).foregroundColor(.black).cornerRadius(8)
                }
                .accessibilityLabel("Castle queenside")
            }
            .padding(.horizontal, 20)

            Spacer(minLength: 0)

            Button(action: executeButtonMove) {
                Text("Move")
                    .font(.system(size: 20)).fontWeight(.bold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(canMakeMove ? Color(red: 0.506, green: 0.714, blue: 0.298) : Color.gray)
                    .cornerRadius(12)
            }
            .disabled(!canMakeMove)
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .padding(.horizontal, 8)
        .onChange(of: game.lastMove) { _, _ in clear() }
    }

    private var canMakeMove: Bool { selectedFile != nil && selectedRank != nil }

    private func clear() {
        selectedPiece = nil; selectedFile = nil; selectedRank = nil
    }

    private func executeButtonMove() {
        guard let f = selectedFile?.lowercased().first, let r = selectedRank,
              let file = ChessMoveParser.fileIndex(f) else { return }
        var intent = MoveIntent()
        intent.piece = selectedPiece.flatMap { PieceKind(rawValue: $0.rawValue) }
        intent.toFile = file
        intent.toRank = r - 1
        game.submit(intents: [intent])
    }
}

// MARK: - Toggle Components
struct TTSToggle: View {
    @Binding var isTTSEnabled: Bool
    
    var body: some View {
        Button(action: {
            isTTSEnabled.toggle()
        }) {
            Image(systemName: isTTSEnabled ? "speaker.wave.3.fill" : "speaker.slash.fill")
                .font(.system(size: 24))
                .foregroundColor(isTTSEnabled ? .white : .gray)
        }
        .accessibilityLabel(isTTSEnabled ? "Text to speech enabled" : "Text to speech disabled")
        .accessibilityHint("Double tap to toggle text to speech")
    }
}

struct BoardVisibilityToggle: View {
    @Binding var isBoardVisible: Bool
    
    var body: some View {
        Button(action: {
            withAnimation(.easeInOut(duration: 0.3)) {
                isBoardVisible.toggle()
            }
        }) {
            Image(systemName: isBoardVisible ? "eye.fill" : "eye.slash.fill")
                .font(.system(size: 24))
                .foregroundColor(isBoardVisible ? .white : .gray)
        }
        .accessibilityLabel(isBoardVisible ? "Board visible" : "Board hidden")
        .accessibilityHint("Double tap to toggle board visibility")
    }
}

// MARK: - Button Components
struct PieceSelectionButton: View {
    let piece: ChessPieceType
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {  // Changed from 2 to 0 to move text closer
                Text(piece.symbol)
                    .font(.system(size: 33.6))
                    .padding(.bottom, -3)  // Move text up by reducing bottom padding
                Text(piece.name)
                    .font(.system(size: 11.88))  // 10.8 * 1.1 = 11.88
                    .fontWeight(.medium)
            }
            .frame(width: 55, height: 55)
            .background(isSelected ? Color.blue : Color.white)
            .foregroundColor(isSelected ? .white : .black)
            .cornerRadius(10)
        }
        .accessibilityLabel("\(piece.name) piece")
        .accessibilityHint("Double tap to select \(piece.name)")
    }
}

struct FileRankButton: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 18))
                .fontWeight(.bold)
                .frame(width: 38, height: 38)
                .background(isSelected ? Color.blue : Color.white)
                .foregroundColor(isSelected ? .white : .black)
                .cornerRadius(8)
        }
        .accessibilityLabel(label)
        .accessibilityHint("Double tap to select \(label)")
    }
}

// MARK: - Chess Piece Type Enum
enum ChessPieceType: String, CaseIterable {
    case king = "King"
    case queen = "Queen"
    case rook = "Rook"
    case bishop = "Bishop"
    case knight = "Knight"
    case pawn = "Pawn"
    
    var name: String {
        self.rawValue
    }
    
    var symbol: String {
        switch self {
        case .king: return "♔"
        case .queen: return "♕"
        case .rook: return "♖"
        case .bishop: return "♗"
        case .knight: return "♘"
        case .pawn: return "♙"
        }
    }
}

