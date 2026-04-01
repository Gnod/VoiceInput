import AVFoundation
import Speech

class SpeechEngine: NSObject {
    var onPartialResult: ((String, Float) -> Void)?
    var onRMSChange: ((Float) -> Void)?

    private var audioEngine: AVAudioEngine?
    private var recognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var finalText: String = ""
    private var completionHandler: ((String?) -> Void)?
    private var rmsCallbackCount = 0
    private var engineReady = false
    private var currentRMS: Float = 0

    // Pre-warmed audio format cache
    private var cachedFormat: AVAudioFormat?
    private var warmupDone = false

    /// Call once at app launch on a background thread to pre-warm audio hardware
    func warmup() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let engine = AVAudioEngine()
            let format = engine.inputNode.outputFormat(forBus: 0)
            engine.stop()
            if format.sampleRate > 0 && format.channelCount > 0 {
                self?.cachedFormat = format
                Log.shared.info("SpeechEngine: warmup done, format=\(format.sampleRate)Hz \(format.channelCount)ch")
            } else {
                Log.shared.info("SpeechEngine: warmup — no valid audio device")
            }
            self?.warmupDone = true
        }
    }

    func startRecognition(language: String) {
        finalText = ""
        rmsCallbackCount = 0
        engineReady = false
        Log.shared.info("SpeechEngine: startRecognition(\(language))")

        let locale = Locale(identifier: language)
        recognizer = SFSpeechRecognizer(locale: locale)
        guard let recognizer = recognizer, recognizer.isAvailable else {
            Log.shared.info("SpeechEngine: ⚠️ recognizer not available for \(language)")
            return
        }

        let engine = AVAudioEngine()
        self.audioEngine = engine

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if #available(macOS 14, *) {
            request.addsPunctuation = true
        }
        self.recognitionRequest = request

        let inputNode = engine.inputNode
        let hwFormat: AVAudioFormat
        if let cached = cachedFormat {
            hwFormat = cached
            Log.shared.info("SpeechEngine: using cached format")
        } else {
            hwFormat = inputNode.outputFormat(forBus: 0)
            Log.shared.info("SpeechEngine: format sampleRate=\(hwFormat.sampleRate) ch=\(hwFormat.channelCount)")
        }

        guard hwFormat.sampleRate > 0 && hwFormat.channelCount > 0 else {
            Log.shared.info("SpeechEngine: ⚠️ no valid audio input device")
            return
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: hwFormat) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
            self?.computeRMS(buffer: buffer)
        }

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self = self else { return }
            if let error = error {
                Log.shared.info("SpeechEngine: error: \(error.localizedDescription)")
            }
            if let result = result {
                let text = result.bestTranscription.formattedString
                self.finalText = text
                let rms = self.currentRMS
                Log.shared.info("SpeechEngine: partial: \(text)")
                self.onPartialResult?(text, rms)
            }
        }

        do {
            engine.prepare()
            try engine.start()
            engineReady = true
            Log.shared.info("SpeechEngine: ✅ engine started")
        } catch {
            Log.shared.info("SpeechEngine: ⚠️ engine failed: \(error)")
        }
    }

    func stopRecognition(completion: @escaping (String?) -> Void) {
        Log.shared.info("SpeechEngine: stop, rms=\(rmsCallbackCount), text='\(finalText)', ready=\(engineReady)")
        completionHandler = completion

        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        recognitionRequest?.endAudio()

        // Wait for final result
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self else { return }
            self.recognitionTask?.cancel()
            self.recognitionTask = nil
            self.recognitionRequest = nil
            self.audioEngine = nil
            self.engineReady = false
            let result = self.finalText.isEmpty ? nil : self.finalText
            Log.shared.info("SpeechEngine: result='\(result ?? "(nil)")'")
            self.completionHandler?(result)
            self.completionHandler = nil
        }
    }

    private func computeRMS(buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData else { return }
        let channelDataValue = channelData.pointee
        let channelDataCount = Int(buffer.frameLength)

        var rms: Float = 0
        for i in 0..<channelDataCount {
            let val = channelDataValue[i]
            rms += val * val
        }
        rms = sqrt(rms / Float(max(channelDataCount, 1)))

        let db = 20 * log10(max(rms, 1e-6))
        let normalized = max(0, min(1, (db + 50) / 50))

        self.currentRMS = normalized
        rmsCallbackCount += 1
        if rmsCallbackCount <= 3 {
            Log.shared.info("SpeechEngine: RMS=\(rms) db=\(db) norm=\(normalized)")
        }
        self.onRMSChange?(normalized)
    }
}
