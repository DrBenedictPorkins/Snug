import AVFoundation
import Observation
import Speech
import SwiftUI

/// Hold-to-talk dictation with Apple's Speech framework. Recognition runs on the iPhone only
/// (`requiresOnDeviceRecognition`); no audio is stored and none leaves the phone.
@MainActor
@Observable
final class Dictation {
    enum State: Equatable { case idle, listening }

    private(set) var state = State.idle
    /// Text recognised since `start`, replaced on each partial result.
    private(set) var transcript = ""
    /// Set when microphone or speech access is off; the view offers Settings.
    var accessDenied = false
    /// A failure while dictating, shown to the person who held the button.
    var failure: String?

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    /// Incremented per session so late callbacks from a previous one are ignored.
    @ObservationIgnored private var generation = 0

    /// True when the current language can be recognised on the iPhone. Without that, dictation is not offered,
    /// because speech would otherwise be sent to Apple's servers.
    static var isAvailable: Bool {
        guard let r = SFSpeechRecognizer() else { return false }
        return r.supportsOnDeviceRecognition
    }

    /// Starts listening. The first time, asks for speech and microphone access instead and does not start:
    /// the system prompt ends the press.
    func start() async {
        guard state == .idle else { return }
        transcript = ""
        failure = nil
        switch SFSpeechRecognizer.authorizationStatus() {
        case .notDetermined:
            _ = await Self.requestSpeechAccess()
            return
        case .denied, .restricted:
            accessDenied = true
            return
        case .authorized:
            break
        @unknown default:
            accessDenied = true
            return
        }
        switch AVAudioApplication.shared.recordPermission {
        case .undetermined:
            _ = await AVAudioApplication.requestRecordPermission()
            return
        case .denied:
            accessDenied = true
            return
        case .granted:
            break
        @unknown default:
            accessDenied = true
            return
        }
        do {
            try begin()
        } catch {
            teardown()
            failure = "Dictation could not start: \(error.localizedDescription)"
        }
    }

    /// Stops listening. The text recognised so far stays in `transcript`.
    func stop() {
        guard state == .listening else { return }
        request?.endAudio()
        teardown()
    }

    private func begin() throws {
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw DictationError.unavailable
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true

        let engine = AVAudioEngine()
        guard Self.installTap(on: engine.inputNode, request: request) else { throw DictationError.noMicrophone }
        engine.prepare()
        try engine.start()

        generation += 1
        self.engine = engine
        self.request = request
        task = Self.recognize(recognizer, request: request, generation: generation, owner: self)
        state = .listening
    }

    fileprivate func receive(text: String?, isFinal: Bool, error: Error?, generation: Int) {
        guard generation == self.generation else { return }
        if let text { transcript = text }
        if isFinal || error != nil {
            task = nil
            if state == .listening { teardown() }
        }
    }

    private func teardown() {
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        engine = nil
        request = nil
        state = .idle
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Nonisolated so the tap block is not main-actor isolated: it runs on the audio thread.
    nonisolated private static func installTap(on node: AVAudioInputNode,
                                               request: SFSpeechAudioBufferRecognitionRequest) -> Bool {
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        return true
    }

    /// Nonisolated for the same reason: results arrive on a Speech framework queue.
    nonisolated private static func recognize(_ recognizer: SFSpeechRecognizer,
                                              request: SFSpeechAudioBufferRecognitionRequest,
                                              generation: Int, owner: Dictation) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { [weak owner] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in
                owner?.receive(text: text, isFinal: isFinal, error: failed ? DictationError.recognition : nil,
                               generation: generation)
            }
        }
    }

    nonisolated private static func requestSpeechAccess() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
    }
}

enum DictationError: Error, LocalizedError {
    case unavailable, noMicrophone, recognition
    var errorDescription: String? {
        switch self {
        case .unavailable: "On-device speech recognition is not available for this language."
        case .noMicrophone: "No microphone input was found."
        case .recognition: "Speech recognition stopped."
        }
    }
}

/// How dictated text joins text already in a field.
enum DictationText {
    /// `base` with `spoken` appended, separated by one space. Either may be empty.
    static func join(_ base: String, _ spoken: String) -> String {
        let s = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return base }
        guard !base.isEmpty else { return s }
        return base.last?.isWhitespace == true ? base + s : base + " " + s
    }
}

/// Full-width microphone bar: hold to dictate into `text`; release to stop. Recognised words are appended to what
/// was in the field when the press began. Not shown when on-device recognition is unavailable.
struct DictationButton: View {
    @Binding var text: String

    @State private var dictation = Dictation()
    @State private var base = ""
    @State private var pressing = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        if Dictation.isAvailable {
            // Full width, so it is in reach of either thumb.
            let listening = dictation.state == .listening
            HStack(spacing: 10) {
                Image(systemName: listening ? "mic.fill" : "mic")
                    .font(.system(size: 20, weight: .semibold))
                Text(listening ? "Listening. Release to stop." : "Hold to dictate")
                    .font(Theme.Fonts.button)
            }
            .foregroundStyle(listening ? Theme.Colors.onAccent : Theme.Colors.accentText)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Capsule().fill(listening ? Theme.Colors.accent : Theme.Colors.fill))
            .contentShape(Capsule())
            .onLongPressGesture(minimumDuration: 0, maximumDistance: 80, perform: {}, onPressingChanged: pressed)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(listening ? "Stop dictation" : "Dictate")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }
            .onChange(of: dictation.transcript) { _, t in
                if dictation.state == .listening || !t.isEmpty { text = DictationText.join(base, t) }
            }
            .onDisappear { dictation.stop() }
            .alert("Dictation is off", isPresented: $dictation.accessDenied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Allow Microphone and Speech Recognition for Snug in Settings.")
            }
            .alert("Dictation stopped", isPresented: Binding(get: { dictation.failure != nil },
                                                              set: { if !$0 { dictation.failure = nil } })) {
                Button("OK") {}
            } message: { Text(dictation.failure ?? "") }
        }
    }

    private func pressed(_ down: Bool) {
        pressing = down
        if down {
            begin()
        } else {
            dictation.stop()
        }
    }

    /// VoiceOver cannot hold: its action starts and stops instead.
    private func toggle() {
        if dictation.state == .listening { dictation.stop() } else { begin() }
    }

    private func begin() {
        base = text
        Task {
            await dictation.start()
            // Released while access or the engine was being set up.
            if !pressing, dictation.state == .listening, !UIAccessibility.isVoiceOverRunning { dictation.stop() }
        }
    }
}
