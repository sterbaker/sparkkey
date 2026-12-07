import Foundation

public struct SSEEvent: Equatable, Sendable {
    public let event: String?
    public let data: String

    public init(event: String?, data: String) {
        self.event = event
        self.data = data
    }
}

/// Incremental Server-Sent Events line parser that handles chunked UTF-8 lines.
public struct SSELineParser: Sendable {
    private var currentEvent: String?
    private var dataLines: [String] = []

    public init() {}

    public mutating func feed(line rawLine: String) -> SSEEvent? {
        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine

        if line.isEmpty {
            return flush()
        }

        if line.hasPrefix(":") {
            return nil
        }

        if line.hasPrefix("event:") {
            currentEvent = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
            return nil
        }

        if line.hasPrefix("data:") {
            var value = String(line.dropFirst(5))
            if value.hasPrefix(" ") {
                value.removeFirst()
            }
            dataLines.append(value)
            return nil
        }

        return nil
    }

    public mutating func finish() -> SSEEvent? {
        flush()
    }

    private mutating func flush() -> SSEEvent? {
        guard !dataLines.isEmpty else {
            currentEvent = nil
            return nil
        }
        let evt = SSEEvent(event: currentEvent, data: dataLines.joined(separator: "\n"))
        currentEvent = nil
        dataLines.removeAll(keepingCapacity: true)
        return evt
    }
}

public enum GeminiInteractionsEventParser {
    public enum ParsedOutput: Equatable, Sendable {
        case event(AIStreamEvent)
        case textChunk(index: Int, text: String)
        case usage(AIUsageStats)
        case error(String)
        case ignore
    }

    public static func parse(
        jsonData: Data,
        model: String
    ) -> ParsedOutput {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let eventType = root["event_type"] as? String else {
            return .ignore
        }

        switch eventType {
        case "interaction.created":
            return .event(.status("Connected to \(model)"))

        case "step.start":
            let index = root["index"] as? Int ?? 0
            let step = root["step"] as? [String: Any] ?? [:]
            let stepType = AIStreamStepType.from(raw: step["type"] as? String)
            let label = (step["name"] as? String) ?? (step["type"] as? String)
            return .event(.stepStart(index: index, stepType: stepType, label: label))

        case "step.delta":
            let index = root["index"] as? Int ?? 0
            let delta = root["delta"] as? [String: Any] ?? [:]
            let deltaType = delta["type"] as? String ?? ""

            switch deltaType {
            case "thought_summary":
                let content = delta["content"] as? [String: Any]
                let text = (content?["text"] as? String) ?? (delta["text"] as? String) ?? ""
                if !text.isEmpty {
                    return .event(.thoughtDelta(index: index, text: text))
                }
                return .ignore

            case "google_search_call":
                let args = delta["arguments"] as? [String: Any] ?? [:]
                let queries = (args["queries"] as? [String]) ?? []
                if !queries.isEmpty {
                    return .event(.searchCall(index: index, queries: queries))
                }
                return .ignore

            case "google_search_result":
                let isError = delta["is_error"] as? Bool ?? false
                let sources = extractSources(from: delta)
                return .event(.searchResult(index: index, isError: isError, sources: sources))

            case "url_context_call":
                let args = delta["arguments"] as? [String: Any] ?? [:]
                let urls = (args["urls"] as? [String]) ?? []
                if !urls.isEmpty {
                    return .event(.urlCall(index: index, urls: urls))
                }
                return .ignore

            case "url_context_result":
                let isError = delta["is_error"] as? Bool ?? false
                return .event(.urlResult(index: index, isError: isError))

            case "text":
                if let text = delta["text"] as? String, !text.isEmpty {
                    return .textChunk(index: index, text: text)
                }
                return .ignore

            default:
                return .ignore
            }

        case "step.stop":
            let index = root["index"] as? Int ?? 0
            return .event(.stepStop(index: index))

        case "interaction.completed":
            if let interaction = root["interaction"] as? [String: Any],
               let rawUsage = interaction["usage"] as? [String: Any] {
                let stats = AIUsageStats(
                    totalTokens: rawUsage["total_tokens"] as? Int,
                    thoughtTokens: rawUsage["total_thought_tokens"] as? Int,
                    outputTokens: rawUsage["total_output_tokens"] as? Int
                )
                return .usage(stats)
            }
            return .ignore

        case "error":
            let errObj = root["error"] as? [String: Any]
            let message = (errObj?["message"] as? String) ?? "Streaming error from Gemini API"
            return .error(message)

        default:
            return .ignore
        }
    }

    private static func extractSources(from dict: [String: Any]) -> [AISearchSource] {
        let candidates = (dict["result"] as? [[String: Any]])
            ?? (dict["results"] as? [[String: Any]])
            ?? (dict["content"] as? [[String: Any]])
            ?? []
        return candidates.compactMap { item in
            let url = (item["url"] as? String) ?? (item["uri"] as? String)
            let title = item["title"] as? String
            guard url != nil || title != nil else { return nil }
            return AISearchSource(title: title, url: url)
        }
    }
}

public enum OpenAIChatChunkParser {
    public struct ParsedChunk: Equatable, Sendable {
        public let reasoning: String?
        public let content: String?
        public let usage: AIUsageStats?
    }

    public static func parse(jsonData: Data) -> ParsedChunk? {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return nil
        }

        let choices = root["choices"] as? [[String: Any]] ?? []
        let delta = (choices.first?["delta"] as? [String: Any]) ?? [:]
        let reasoning = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String)
        let content = delta["content"] as? String

        var usage: AIUsageStats?
        if let rawUsage = root["usage"] as? [String: Any] {
            usage = AIUsageStats(
                totalTokens: rawUsage["total_tokens"] as? Int,
                thoughtTokens: nil,
                outputTokens: rawUsage["completion_tokens"] as? Int
            )
        }

        if reasoning == nil, content == nil, usage == nil {
            return nil
        }
        return ParsedChunk(reasoning: reasoning, content: content, usage: usage)
    }
}
