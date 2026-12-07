import AVFoundation
import Foundation

/// Handles 16kHz 16-bit mono PCM microphone capture and 24kHz 16-bit mono PCM speaker playback
/// for Gemini 3.8 Live and Gemini 3.5 Transcribe Live.
final class VoiceAudioEngine: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let playbackFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 24_000,
        channels: 1,
        interleaved: false
    )!
    private let captureTargetFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: 16_000,
        channels: 1,
        interleaved: true
    )!

    private var converter: AVAudioConverter?
    private var isRunning = false
    private let lock = NSLock()

    func start(
        enablePlayback: Bool,
        onPCM16kChunk: @escaping @Sendable (Data) -> Void
    ) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !isRunning else { return }

        #if os(iOS)
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(
            enablePlayback ? .playAndRecord : .record,
            mode: .voiceChat,
            options: [.defaultToSpeaker, .allowBluetoothHFP]
        )
        try audioSession.setPreferredSampleRate(16_000)
        try audioSession.setActive(true)
        #endif

        let inputNode = engine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        self.converter = AVAudioConverter(from: hwFormat, to: captureTargetFormat)

        if enablePlayback {
            if !engine.attachedNodes.contains(playerNode) {
                engine.attach(playerNode)
                engine.connect(playerNode, to: engine.mainMixerNode, format: playbackFormat)
            }
        }

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1600, format: hwFormat) { [weak self] buffer, _ in
            guard let self, let converter = self.converter else { return }
            let ratio = self.captureTargetFormat.sampleRate / hwFormat.sampleRate
            let outCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let outBuffer = AVAudioPCMBuffer(
                pcmFormat: self.captureTargetFormat,
                frameCapacity: outCapacity
            ) else { return }

            var error: NSError?
            var consumed = false
            converter.convert(to: outBuffer, error: &error) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return buffer
            }

            guard error == nil,
                  outBuffer.frameLength > 0,
                  let int16Ptr = outBuffer.int16ChannelData else { return }

            let byteCount = Int(outBuffer.frameLength) * MemoryLayout<Int16>.size
            let data = Data(bytes: int16Ptr[0], count: byteCount)
            onPCM16kChunk(data)
        }

        engine.prepare()
        try engine.start()
        if enablePlayback {
            playerNode.play()
        }
        isRunning = true
    }

    func enqueuePlaybackPCM24k(_ pcm16LittleEndian: Data) {
        let sampleCount = pcm16LittleEndian.count / MemoryLayout<Int16>.size
        guard sampleCount > 0,
              let buffer = AVAudioPCMBuffer(
                pcmFormat: playbackFormat,
                frameCapacity: AVAudioFrameCount(sampleCount)
              ),
              let floatPtr = buffer.floatChannelData else { return }

        buffer.frameLength = AVAudioFrameCount(sampleCount)
        pcm16LittleEndian.withUnsafeBytes { raw in
            let int16Buf = raw.bindMemory(to: Int16.self)
            for i in 0..<sampleCount {
                floatPtr[0][i] = Float(int16Buf[i]) / Float(Int16.max)
            }
        }

        playerNode.scheduleBuffer(buffer, completionHandler: nil)
        if !playerNode.isPlaying {
            playerNode.play()
        }
    }

    func clearPlayback() {
        playerNode.stop()
        playerNode.play()
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        playerNode.stop()
        engine.stop()
        isRunning = false
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}
