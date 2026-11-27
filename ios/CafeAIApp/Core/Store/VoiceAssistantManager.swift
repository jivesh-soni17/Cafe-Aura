import AVFoundation
import Foundation
import Speech

@MainActor
final class VoiceAssistantManager: NSObject, ObservableObject {
    @Published var isListening = false
    @Published var isSpeaking = false
    @Published var transcript = ""
    @Published var errorMessage: String?

    private let synthesizer = AVSpeechSynthesizer()
    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggleListening(localeIdentifier: String = "en-IN", onFinalResult: @escaping (String) -> Void) {
        if isListening {
            stopListening(deliverFinal: true, onFinalResult: onFinalResult)
        } else {
            Task {
                await startListening(localeIdentifier: localeIdentifier, onFinalResult: onFinalResult)
            }
        }
    }

    func startListening(localeIdentifier: String = "en-IN", onFinalResult: @escaping (String) -> Void) async {
        errorMessage = nil
        stopSpeaking()

        let speechStatus = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status)
            }
        }
        guard speechStatus == .authorized else {
            errorMessage = "Speech recognition permission denied. Enable it in iOS Settings."
            return
        }

        let micAllowed: Bool = await withCheckedContinuation { cont in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                cont.resume(returning: granted)
            }
        }
        guard micAllowed else {
            errorMessage = "Microphone permission denied. Enable it in iOS Settings."
            return
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)), recognizer.isAvailable else {
            errorMessage = "Speech recognizer unavailable right now."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let engine = AVAudioEngine()
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true

            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }

            engine.prepare()
            try engine.start()

            self.audioEngine = engine
            self.recognitionRequest = request
            self.transcript = ""
            self.isListening = true
            HapticBridge.lightImpact()

            self.recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                        if result.isFinal {
                            self.stopListening(deliverFinal: true, onFinalResult: onFinalResult)
                        }
                    } else if error != nil {
                        self.stopListening(deliverFinal: !self.transcript.isEmpty, onFinalResult: onFinalResult)
                    }
                }
            }
        } catch {
            errorMessage = "Could not start voice input: \(error.localizedDescription)"
            stopListening(deliverFinal: false, onFinalResult: onFinalResult)
        }
    }

    func stopListening(deliverFinal: Bool = false, onFinalResult: ((String) -> Void)? = nil) {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()

        audioEngine = nil
        recognitionRequest = nil
        recognitionTask = nil
        let captured = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        isListening = false

        if deliverFinal, !captured.isEmpty {
            onFinalResult?(captured)
        }
    }

    func speak(_ text: String, localeIdentifier: String = "en-IN") {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        stopSpeaking()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
            try session.setActive(true)
        } catch {
            // Continue speaking with default audio session
        }
        let utterance = AVSpeechUtterance(string: cleaned)
        utterance.voice = AVSpeechSynthesisVoice(language: localeIdentifier) ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.5
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
    }
}

extension VoiceAssistantManager: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }
}
