import Foundation

public final class AIClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func streamAsk(
        request: AIAskRequest,
        config: AIConfig,
        apiKey: String?
    ) -> AsyncThrowingStream<AIStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.runStream(
                        request: request,
                        config: config,
                        apiKey: apiKey,
                        continuation: continuation
                    )
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func runStream(
        request: AIAskRequest,
        config: AIConfig,
        apiKey: String?,
        continuation: AsyncThrowingStream<AIStreamEvent, Error>.Continuation
    ) async throws {
        let sanitizedQuoted = PromptBuilder.sanitize(request.quotedText ?? "", stripPII: config.stripPII)
        let sanitizedDraft = PromptBuilder.sanitize(request.draftText ?? "", stripPII: config.stripPII)
        let combinedInput = [sanitizedQuoted, sanitizedDraft].filter { !$0.isEmpty }.joined(separator: "\n---\n")

        if combinedInput.isEmpty && (request.instruction?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            throw AIClientError.emptyInput
        }

        let systemInstruction = PromptBuilder.systemInstruction(for: request.preset)
        let userInput = PromptBuilder.buildUserPrompt(
            sanitizedQuoted: sanitizedQuoted,
            sanitizedDraft: sanitizedDraft,
            instruction: request.instruction
        )

        let startedAt = Date()
        let forceSearch = request.preset == .factCheck || request.preset == .checkDraft

        switch config.provider {
        case .gemini:
            guard let apiKey, !apiKey.isEmpty else {
                throw AIClientError.missingAPIKey(.gemini)
            }
            let useWebSearch = request.useWebSearch ?? (forceSearch ? true : config.geminiUseSearch)
            let includeURLContext = PromptBuilder.containsURL(combinedInput)

            let (reply, usage) = try await streamGemini(
                apiKey: apiKey,
                model: config.geminiModel,
                systemInstruction: systemInstruction,
                userInput: userInput,
                useWebSearch: useWebSearch,
                includeURLContext: includeURLContext,
                continuation: continuation
            )

            let latencyMs = Int(Date().timeIntervalSince(startedAt) * 1000)
            continuation.yield(.completed(AIAskResponse(
                reply: reply,
                provider: .gemini,
                model: config.geminiModel,
                sanitizedInput: combinedInput,
                latencyMs: latencyMs,
                usage: usage
            )))

        case .venice:
            guard let apiKey, !apiKey.isEmpty else {
                throw AIClientError.missingAPIKey(.venice)
            }
            let useWebSearch = request.useWebSearch ?? (forceSearch ? true : config.veniceUseWebSearch)
            let extraBody: [String: Any] = [
                "venice_parameters": [
                    "include_venice_system_prompt": false,
                    "enable_web_search": useWebSearch ? "on" : "off",
                ]
            ]

            let (reply, usage) = try await streamOpenAICompatible(
                providerLabel: "Venice.ai",
                baseURL: config.veniceBaseURL,
                apiKey: apiKey,
                model: config.veniceModel,
                systemInstruction: systemInstruction,
                userInput: userInput,
                extraBody: extraBody,
                continuation: continuation
            )

            let latencyMs = Int(Date().timeIntervalSince(startedAt) * 1000)
            continuation.yield(.completed(AIAskResponse(
                reply: reply,
                provider: .venice,
                model: config.veniceModel,
                sanitizedInput: combinedInput,
                latencyMs: latencyMs,
                usage: usage
            )))

        case .custom:
            let (reply, usage) = try await streamOpenAICompatible(
                providerLabel: "Custom AI endpoint",
                baseURL: config.customBaseURL,
                apiKey: apiKey,
                model: config.customModel,
                systemInstruction: systemInstruction,
                userInput: userInput,
                extraBody: [:],
                continuation: continuation
            )

            let latencyMs = Int(Date().timeIntervalSince(startedAt) * 1000)
            continuation.yield(.completed(AIAskResponse(
                reply: reply,
                provider: .custom,
                model: config.customModel,
                sanitizedInput: combinedInput,
                latencyMs: latencyMs,
                usage: usage
            )))
        }
    }

    private func streamGemini(
        apiKey: String,
        model: String,
        systemInstruction: String,
        userInput: String,
        useWebSearch: Bool,
        includeURLContext: Bool,
        continuation: AsyncThrowingStream<AIStreamEvent, Error>.Continuation
    ) async throws -> (String, AIUsageStats?) {
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1/interactions") else {
            throw AIClientError.invalidURL("https://generativelanguage.googleapis.com/v1/interactions")
        }

        var body: [String: Any] = [
            "model": model,
            "store": false,
            "stream": true,
            "system_instruction": systemInstruction,
            "input": userInput,
            "generation_config": [
                "thinking_summaries": "auto",
            ],
        ]

        if useWebSearch {
            var tools: [[String: Any]] = [["type": "google_search"]]
            if includeURLContext {
                tools.append(["type": "url_context"])
            }
            body["tools"] = tools
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await session.bytes(for: urlRequest)
        try await validateHTTPResponse(response: response, bytes: bytes, providerLabel: "Gemini")

        var parser = SSELineParser()
        var outputText = ""
        var usage: AIUsageStats?

        for try await line in bytes.lines {
            try Task.checkCancellation()
            if let sse = parser.feed(line: line) {
                try handleGeminiSSE(
                    sse: sse,
                    model: model,
                    outputText: &outputText,
                    usage: &usage,
                    continuation: continuation
                )
            }
        }
        if let sse = parser.finish() {
            try handleGeminiSSE(
                sse: sse,
                model: model,
                outputText: &outputText,
                usage: &usage,
                continuation: continuation
            )
        }

        let trimmed = outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AIClientError.emptyResponse("Gemini")
        }
        return (trimmed, usage)
    }

    private func handleGeminiSSE(
        sse: SSEEvent,
        model: String,
        outputText: inout String,
        usage: inout AIUsageStats?,
        continuation: AsyncThrowingStream<AIStreamEvent, Error>.Continuation
    ) throws {
        guard sse.data != "[DONE]", let data = sse.data.data(using: .utf8) else {
            return
        }
        switch GeminiInteractionsEventParser.parse(jsonData: data, model: model) {
        case .event(let evt):
            continuation.yield(evt)
        case .textChunk(let index, let text):
            outputText += text
            continuation.yield(.textDelta(index: index, text: text))
        case .usage(let stats):
            usage = stats
        case .error(let msg):
            throw AIClientError.streamError(msg)
        case .ignore:
            break
        }
    }

    private func streamOpenAICompatible(
        providerLabel: String,
        baseURL: String,
        apiKey: String?,
        model: String,
        systemInstruction: String,
        userInput: String,
        extraBody: [String: Any],
        continuation: AsyncThrowingStream<AIStreamEvent, Error>.Continuation
    ) async throws -> (String, AIUsageStats?) {
        let cleanBase = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let endpointString = cleanBase.hasSuffix("/chat/completions")
            ? cleanBase
            : "\(cleanBase)/chat/completions"

        guard let url = URL(string: endpointString) else {
            throw AIClientError.invalidURL(endpointString)
        }

        var body: [String: Any] = [
            "model": model,
            "stream": true,
            "messages": [
                ["role": "system", "content": systemInstruction],
                ["role": "user", "content": userInput],
            ],
        ]
        for (k, v) in extraBody {
            body[k] = v
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let apiKey, !apiKey.isEmpty {
            urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await session.bytes(for: urlRequest)
        try await validateHTTPResponse(response: response, bytes: bytes, providerLabel: providerLabel)

        continuation.yield(.status("Connected to \(providerLabel)"))

        var parser = SSELineParser()
        var startedThought = false
        var stoppedThought = false
        var startedOutput = false
        var outputText = ""
        var usage: AIUsageStats?

        for try await line in bytes.lines {
            try Task.checkCancellation()
            if let sse = parser.feed(line: line) {
                processOpenAISSE(
                    sse: sse,
                    startedThought: &startedThought,
                    stoppedThought: &stoppedThought,
                    startedOutput: &startedOutput,
                    outputText: &outputText,
                    usage: &usage,
                    continuation: continuation
                )
            }
        }
        if let sse = parser.finish() {
            processOpenAISSE(
                sse: sse,
                startedThought: &startedThought,
                stoppedThought: &stoppedThought,
                startedOutput: &startedOutput,
                outputText: &outputText,
                usage: &usage,
                continuation: continuation
            )
        }

        if startedThought && !stoppedThought {
            continuation.yield(.stepStop(index: 0))
        }
        if startedOutput {
            continuation.yield(.stepStop(index: 1))
        }

        let trimmed = outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AIClientError.emptyResponse(providerLabel)
        }
        return (trimmed, usage)
    }

    private func processOpenAISSE(
        sse: SSEEvent,
        startedThought: inout Bool,
        stoppedThought: inout Bool,
        startedOutput: inout Bool,
        outputText: inout String,
        usage: inout AIUsageStats?,
        continuation: AsyncThrowingStream<AIStreamEvent, Error>.Continuation
    ) {
        guard sse.data != "[DONE]",
              let data = sse.data.data(using: .utf8),
              let chunk = OpenAIChatChunkParser.parse(jsonData: data) else {
            return
        }

        if let reasoning = chunk.reasoning, !reasoning.isEmpty {
            if !startedThought {
                startedThought = true
                continuation.yield(.stepStart(index: 0, stepType: .thought, label: "Thinking"))
            }
            continuation.yield(.thoughtDelta(index: 0, text: reasoning))
        }

        if let content = chunk.content, !content.isEmpty {
            if startedThought && !stoppedThought {
                stoppedThought = true
                continuation.yield(.stepStop(index: 0))
            }
            if !startedOutput {
                startedOutput = true
                continuation.yield(.stepStart(index: 1, stepType: .modelOutput, label: nil))
            }
            outputText += content
            continuation.yield(.textDelta(index: 1, text: content))
        }

        if let chunkUsage = chunk.usage {
            usage = chunkUsage
        }
    }

    private func validateHTTPResponse(
        response: URLResponse,
        bytes: URLSession.AsyncBytes,
        providerLabel: String
    ) async throws {
        guard let http = response as? HTTPURLResponse else {
            return
        }
        guard (200..<300).contains(http.statusCode) else {
            var collected = ""
            for try await line in bytes.lines {
                collected += line
                if collected.count > 600 { break }
            }
            var message = collected.isEmpty ? HTTPURLResponse.localizedString(forStatusCode: http.statusCode) : String(collected.prefix(300))
            if let data = collected.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let err = json["error"] as? [String: Any], let m = err["message"] as? String {
                    message = m
                } else if let errs = json["errors"] as? [[String: Any]], let m = errs.first?["message"] as? String {
                    message = m
                }
            }
            throw AIClientError.httpError(statusCode: http.statusCode, message: "\(providerLabel): \(message)")
        }
    }
}
