import Foundation

public enum AIProviderID: String, Codable, CaseIterable, Sendable, Identifiable {
    case gemini
    case venice
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gemini: return "Gemini API"
        case .venice: return "Venice.ai"
        case .custom: return "Custom / OpenAI"
        }
    }
}

public enum AIPresetID: String, Codable, CaseIterable, Sendable, Identifiable {
    case answer
    case factCheck = "fact-check"
    case explain
    case witty
    case checkDraft = "check-draft"
    case answerDraft = "answer-draft"
    case polishDraft = "polish-draft"
    case custom

    public var id: String { rawValue }
}

public struct AIModelOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String

    public init(id: String, label: String) {
        self.id = id
        self.label = label
    }

    public static let geminiOptions: [AIModelOption] = [
        .init(id: "gemini-4-hydrogen", label: "Gemini 4 Hydrogen (Fast & balanced)"),
        .init(id: "gemini-4-argon", label: "Gemini 4 Argon (Reasoning)"),
        .init(id: "gemini-4-neon", label: "Gemini 4 Neon (Frontier)"),
        .init(id: "gemini-3.5-flash-lite", label: "Gemini 3.5 Flash-Lite (Ultra-fast)"),
    ]

    public static let veniceOptions: [AIModelOption] = [
        .init(id: "llama-3.3-70b", label: "Llama 3.3 70B"),
        .init(id: "qwen3-235b", label: "Qwen 3 235B"),
        .init(id: "deepseek-r1-671b", label: "DeepSeek R1 671B"),
        .init(id: "mistral-31-24b", label: "Mistral 3.1 24B"),
    ]
}

public struct AIConfig: Codable, Equatable, Sendable {
    public var provider: AIProviderID
    public var geminiModel: String
    public var geminiUseSearch: Bool
    public var veniceModel: String
    public var veniceBaseURL: String
    public var veniceUseWebSearch: Bool
    public var customBaseURL: String
    public var customModel: String
    public var stripPII: Bool
    public var includeAILabel: Bool
    public var voiceModel: String
    public var transcribeModel: String

    public static let `default` = AIConfig(
        provider: .gemini,
        geminiModel: "gemini-4-hydrogen",
        geminiUseSearch: true,
        veniceModel: "llama-3.3-70b",
        veniceBaseURL: "https://api.venice.ai/api/v1",
        veniceUseWebSearch: false,
        customBaseURL: "http://localhost:11434/v1",
        customModel: "llama3.2",
        stripPII: false,
        includeAILabel: true,
        voiceModel: "gemini-3.8-live",
        transcribeModel: "gemini-3.5-transcribe-live"
    )

    public var activeModelName: String {
        switch provider {
        case .gemini: return geminiModel
        case .venice: return veniceModel
        case .custom: return customModel
        }
    }

    public init(
        provider: AIProviderID = .gemini,
        geminiModel: String = "gemini-4-hydrogen",
        geminiUseSearch: Bool = true,
        veniceModel: String = "llama-3.3-70b",
        veniceBaseURL: String = "https://api.venice.ai/api/v1",
        veniceUseWebSearch: Bool = false,
        customBaseURL: String = "http://localhost:11434/v1",
        customModel: String = "llama3.2",
        stripPII: Bool = false,
        includeAILabel: Bool = true,
        voiceModel: String = "gemini-3.8-live",
        transcribeModel: String = "gemini-3.5-transcribe-live"
    ) {
        self.provider = provider
        self.geminiModel = geminiModel
        self.geminiUseSearch = geminiUseSearch
        self.veniceModel = veniceModel
        self.veniceBaseURL = veniceBaseURL
        self.veniceUseWebSearch = veniceUseWebSearch
        self.customBaseURL = customBaseURL
        self.customModel = customModel
        self.stripPII = stripPII
        self.includeAILabel = includeAILabel
        self.voiceModel = voiceModel
        self.transcribeModel = transcribeModel
    }
}

public struct AIAskRequest: Sendable, Equatable {
    public var quotedText: String?
    public var draftText: String?
    public var preset: AIPresetID
    public var instruction: String?
    public var useWebSearch: Bool?

    public init(
        quotedText: String? = nil,
        draftText: String? = nil,
        preset: AIPresetID,
        instruction: String? = nil,
        useWebSearch: Bool? = nil
    ) {
        self.quotedText = quotedText
        self.draftText = draftText
        self.preset = preset
        self.instruction = instruction
        self.useWebSearch = useWebSearch
    }
}

public struct AIUsageStats: Equatable, Sendable {
    public let totalTokens: Int?
    public let thoughtTokens: Int?
    public let outputTokens: Int?

    public init(totalTokens: Int? = nil, thoughtTokens: Int? = nil, outputTokens: Int? = nil) {
        self.totalTokens = totalTokens
        self.thoughtTokens = thoughtTokens
        self.outputTokens = outputTokens
    }
}

public struct AIAskResponse: Equatable, Sendable {
    public let reply: String
    public let provider: AIProviderID
    public let model: String
    public let sanitizedInput: String
    public let latencyMs: Int
    public let usage: AIUsageStats?

    public init(
        reply: String,
        provider: AIProviderID,
        model: String,
        sanitizedInput: String,
        latencyMs: Int,
        usage: AIUsageStats? = nil
    ) {
        self.reply = reply
        self.provider = provider
        self.model = model
        self.sanitizedInput = sanitizedInput
        self.latencyMs = latencyMs
        self.usage = usage
    }
}

public enum AIStreamStepType: String, Sendable, Equatable {
    case thought
    case googleSearchCall = "google_search_call"
    case googleSearchResult = "google_search_result"
    case urlContextCall = "url_context_call"
    case urlContextResult = "url_context_result"
    case modelOutput = "model_output"
    case other

    public static func from(raw: String?) -> AIStreamStepType {
        guard let raw else { return .other }
        return AIStreamStepType(rawValue: raw) ?? .other
    }
}

public struct AISearchSource: Equatable, Sendable, Identifiable {
    public var id: String { url ?? title ?? UUID().uuidString }
    public let title: String?
    public let url: String?

    public init(title: String? = nil, url: String? = nil) {
        self.title = title
        self.url = url
    }
}

public enum AIStreamEvent: Equatable, Sendable {
    case status(String)
    case stepStart(index: Int, stepType: AIStreamStepType, label: String?)
    case thoughtDelta(index: Int, text: String)
    case searchCall(index: Int, queries: [String])
    case searchResult(index: Int, isError: Bool, sources: [AISearchSource])
    case urlCall(index: Int, urls: [String])
    case urlResult(index: Int, isError: Bool)
    case textDelta(index: Int, text: String)
    case stepStop(index: Int)
    case completed(AIAskResponse)
}

public enum AIClientError: LocalizedError, Sendable {
    case emptyInput
    case missingAPIKey(AIProviderID)
    case invalidURL(String)
    case httpError(statusCode: Int, message: String)
    case emptyResponse(String)
    case streamError(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "No message or draft text to send to AI."
        case .missingAPIKey(let provider):
            return "No \(provider.displayName) API key configured. Open SparkKey app → Settings to add your key."
        case .invalidURL(let url):
            return "Invalid endpoint URL: \(url)"
        case .httpError(let code, let message):
            return "API error (\(code)): \(message)"
        case .emptyResponse(let provider):
            return "\(provider) returned an empty response."
        case .streamError(let message):
            return message
        }
    }
}
