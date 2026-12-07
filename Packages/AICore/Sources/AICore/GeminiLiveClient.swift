import Foundation

public enum GeminiLiveMode: Sendable, Equatable {
    /// Bidirectional voice conversation using `gemini-3.8-live` (16kHz PCM in, 24kHz PCM out).
    case voiceAgent(model: String, systemInstruction: String)
    /// Real-time smart dictation using `gemini-3.5-transcribe-live` (`mode: "smart"`).
    case smartTranscribe(model: String)
}

public enum GeminiLiveEvent: Sendable, Equatable {
    case setupComplete
    case audioChunk(Data) // 24kHz 16-bit mono PCM
    case inputTranscript(text: String, isFinal: Bool)
    case outputTranscript(text: String)
    case interrupted
    case turnComplete
    case closed(String?)
}

public enum GeminiLiveProtocol {
    public static func websocketURL(apiKey: String) -> URL? {
        var components = URLComponents(string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent")
        components?.queryItems = [URLQueryItem(name: "key", value: apiKey)]
        return components?.url
    }

    public static func setupMessage(mode: GeminiLiveMode) throws -> String {
        let payload: [String: Any]
        switch mode {
        case .voiceAgent(let model, let systemInstruction):
            let fullModel = model.hasPrefix("models/") ? model : "models/\(model)"
            payload = [
                "setup": [
                    "model": fullModel,
                    "generationConfig": [
                        "responseModalities": ["AUDIO"],
                    ],
                    "systemInstruction": [
                        "parts": [["text": systemInstruction]],
                    ],
                    "inputAudioTranscription": [:],
                    "outputAudioTranscription": [:],
                ]
            ]

        case .smartTranscribe(let model):
            let fullModel = model.hasPrefix("models/") ? model : "models/\(model)"
            payload = [
                "setup": [
                    "model": fullModel,
                    "generationConfig": [
                        "responseModalities": ["TEXT"],
                        "speechConfig": [
                            "voiceConfig": [:],
                        ],
                    ],
                    "inputAudioTranscription": [
                        "mode": "smart",
                    ],
                ]
            ]
        }

        let data = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    public static func realtimeAudioMessage(pcm16kMono: Data) throws -> String {
        let payload: [String: Any] = [
            "realtimeInput": [
                "audio": [
                    "data": pcm16kMono.base64EncodedString(),
                    "mimeType": "audio/pcm;rate=16000",
                ]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    public static func realtimeAudioStreamEndMessage() throws -> String {
        let payload: [String: Any] = [
            "realtimeInput": [
                "audioStreamEnd": true,
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    public static func realtimeTextMessage(_ text: String) throws -> String {
        let payload: [String: Any] = [
            "realtimeInput": [
                "text": text,
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    /// Parses a single server frame into 0..N events (a single frame may carry audio + transcripts together).
    public static func parseServerFrame(_ data: Data) -> [GeminiLiveEvent] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        var events: [GeminiLiveEvent] = []

        if root["setupComplete"] != nil {
            events.append(.setupComplete)
        }

        if let serverContent = root["serverContent"] as? [String: Any] {
            if let interrupted = serverContent["interrupted"] as? Bool, interrupted {
                events.append(.interrupted)
            }

            if let modelTurn = serverContent["modelTurn"] as? [String: Any],
               let parts = modelTurn["parts"] as? [[String: Any]] {
                for part in parts {
                    if let inlineData = part["inlineData"] as? [String: Any],
                       let b64 = inlineData["data"] as? String,
                       let pcm = Data(base64Encoded: b64) {
                        events.append(.audioChunk(pcm))
                    }
                }
            }

            if let interim = serverContent["interimInputTranscription"] as? [String: Any],
               let text = interim["text"] as? String, !text.isEmpty {
                events.append(.inputTranscript(text: text, isFinal: false))
            }

            if let finalIn = serverContent["inputTranscription"] as? [String: Any],
               let text = finalIn["text"] as? String, !text.isEmpty {
                events.append(.inputTranscript(text: text, isFinal: true))
            }

            if let outTx = serverContent["outputTranscription"] as? [String: Any],
               let text = outTx["text"] as? String, !text.isEmpty {
                events.append(.outputTranscript(text: text))
            }

            if let turnComplete = serverContent["turnComplete"] as? Bool, turnComplete {
                events.append(.turnComplete)
            }
        }

        return events
    }
}

public actor GeminiLiveSession {
    private var wsTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func connect(
        apiKey: String,
        mode: GeminiLiveMode
    ) throws -> AsyncStream<GeminiLiveEvent> {
        guard let url = GeminiLiveProtocol.websocketURL(apiKey: apiKey) else {
            throw AIClientError.invalidURL("Gemini Live WebSocket URL")
        }

        disconnect()

        let task = session.webSocketTask(with: url)
        self.wsTask = task
        task.resume()

        let setupJSON = try GeminiLiveProtocol.setupMessage(mode: mode)

        return AsyncStream { continuation in
            let recv = Task {
                do {
                    try await task.send(.string(setupJSON))
                    while !Task.isCancelled {
                        let message = try await task.receive()
                        let rawData: Data
                        switch message {
                        case .data(let d):
                            rawData = d
                        case .string(let s):
                            rawData = Data(s.utf8)
                        @unknown default:
                            continue
                        }
                        for evt in GeminiLiveProtocol.parseServerFrame(rawData) {
                            continuation.yield(evt)
                        }
                    }
                } catch {
                    if !Task.isCancelled {
                        continuation.yield(.closed(error.localizedDescription))
                    }
                }
                continuation.finish()
            }
            self.setReceiveTask(recv)
            continuation.onTermination = { _ in
                recv.cancel()
            }
        }
    }

    private func setReceiveTask(_ task: Task<Void, Never>) {
        self.receiveTask = task
    }

    public func sendAudioChunk(_ pcm16kMono: Data) async throws {
        guard let wsTask else { return }
        let msg = try GeminiLiveProtocol.realtimeAudioMessage(pcm16kMono: pcm16kMono)
        try await wsTask.send(.string(msg))
    }

    public func sendAudioStreamEnd() async throws {
        guard let wsTask else { return }
        let msg = try GeminiLiveProtocol.realtimeAudioStreamEndMessage()
        try await wsTask.send(.string(msg))
    }

    public func sendText(_ text: String) async throws {
        guard let wsTask else { return }
        let msg = try GeminiLiveProtocol.realtimeTextMessage(text)
        try await wsTask.send(.string(msg))
    }

    public func disconnect() {
        receiveTask?.cancel()
        receiveTask = nil
        wsTask?.cancel(with: .normalClosure, reason: nil)
        wsTask = nil
    }
}
