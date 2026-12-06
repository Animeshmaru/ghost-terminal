import AVFoundation
import Speech

/// Push-to-toggle dictation: `start()` listens to the microphone and streams partial text,
/// `stop()` finishes and hands the final transcript to `onFinal`.
/// Tries on-device recognition first; if that fails (e.g. the offline model for your language is
/// not installed) it retries with Apple's server recognition. Errors are reported, never swallowed.
final class VoiceInput {
    var onPartial: ((String) -> Void)?
    var onFinal: ((String) -> Void)?
    var onError: ((String) -> Void)?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var latest = ""
    private var delivered = true
    private var usingOnDevice = false
    private var triedServer = false
    private(set) var isListening = false
    /// Bumped on every new recognition, so a late timer from an earlier one can't end the current one.
    private var session = 0

    func toggle() { isListening ? stop() : start() }

    func start() {
        guard !isListening else { return }
        authorize { [weak self] ok, message in
            guard let self else { return }
            guard ok else { self.onError?(message); return }
            self.triedServer = false
            self.begin(onDevice: self.recognizer?.supportsOnDeviceRecognition ?? false)
        }
    }

    func stop() {
        guard isListening else { return }
        isListening = false
        stopAudio()
        request?.endAudio()
        Log.write("voice: stop, waiting for final result")
        // The final result normally arrives within a moment; deliver what we have if it doesn't.
        let current = session
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self, self.session == current else { return }
            self.deliver()
        }
    }

    /// Stop without sending anything (panic hide).
    func cancel() {
        delivered = true
        if isListening { isListening = false; stopAudio() }
        task?.cancel()
        task = nil
        request = nil
    }

    /// Ask for Speech Recognition + Microphone now (macOS shows each prompt only once).
    func authorize(_ done: @escaping (Bool, String) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                Log.write("voice: speech authorization = \(status.rawValue)")
                guard status == .authorized else {
                    done(false, "Speech Recognition not allowed — System Settings › Privacy & Security › Speech Recognition")
                    return
                }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async {
                        Log.write("voice: microphone granted = \(granted)")
                        done(granted, granted ? "" : "Microphone not allowed — System Settings › Privacy & Security › Microphone")
                    }
                }
            }
        }
    }

    private func stopAudio() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }

    private func begin(onDevice: Bool) {
        guard let recognizer, recognizer.isAvailable else {
            onError?("Speech recognition unavailable for \(Locale.current.identifier)")
            return
        }
        task?.cancel()
        stopAudio()
        session += 1
        latest = ""
        delivered = false
        usingOnDevice = onDevice

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        req.requiresOnDeviceRecognition = onDevice
        request = req

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            onError?("No microphone input found")
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in req.append(buffer) }
        engine.prepare()
        do { try engine.start() } catch {
            stopAudio()
            onError?("Mic error: \(error.localizedDescription)")
            return
        }
        isListening = true
        Log.write("voice: listening (locale \(recognizer.locale.identifier), onDevice \(onDevice))")

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async { self?.handle(result: result, error: error, request: req) }
        }
    }

    private func handle(result: SFSpeechRecognitionResult?, error: Error?, request req: SFSpeechAudioBufferRecognitionRequest) {
        guard req === request else { return }   // stale callback from a replaced request
        if let result {
            latest = result.bestTranscription.formattedString
            if result.isFinal { deliver(); return }
            if isListening { onPartial?(latest) }
        }
        guard let error else { return }
        Log.write("voice: recognition error (onDevice \(usingOnDevice)): \(error.localizedDescription)")
        if latest.isEmpty && usingOnDevice && !triedServer {
            // Offline model missing or failed: retry with server recognition.
            triedServer = true
            let wasListening = isListening
            isListening = false
            if wasListening {
                begin(onDevice: false)
            } else {
                onError?("On-device recognition failed — press the voice hotkey and try again")
                delivered = true
            }
            return
        }
        if isListening {
            isListening = false
            stopAudio()
            if latest.isEmpty { onError?("Voice error: \(error.localizedDescription)"); delivered = true; return }
        }
        deliver()
    }

    private func deliver() {
        guard !delivered else { return }
        delivered = true
        if isListening { isListening = false; stopAudio() }
        task = nil
        request = nil
        let text = latest.trimmingCharacters(in: .whitespacesAndNewlines)
        Log.write("voice: delivering \(text.count) characters")
        if text.isEmpty { onError?("Didn't catch any speech — check your input mic in System Settings › Sound") }
        else { onFinal?(text) }
    }
}

/// Small event log at ~/Library/Logs/GhostTerminal.log (events only, never terminal or voice text).
enum Log {
    private static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/GhostTerminal.log")
    static func write(_ msg: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(msg)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: url)
        }
    }
}
