import Foundation

public enum PromptBuilder {
    public static func systemInstruction(for preset: AIPresetID) -> String {
        switch preset {
        case .answer:
            return "You are helping draft a direct, accurate reply to a single chat message. Be concise (1-4 sentences unless more detail is needed), use clean plain text only (no markdown asterisks like ** or *, no # headers), and directly answer the question or claim."
        case .factCheck:
            return "You are fact-checking a single chat message. State clearly whether the claim is true, false, misleading, or nuanced, and briefly explain why in 2-4 plain-text sentences suitable for a chat reply. Use clean plain text only—no markdown asterisks (**, *) or # headers."
        case .explain:
            return "Explain the concept or answer the question in this chat message clearly and simply, like explaining to a smart friend. Keep it concise (2-4 sentences) using clean plain text only—no markdown asterisks (**, *) or # headers."
        case .witty:
            return "Draft a short, sharp, witty (but still helpful and accurate) reply to this chat message. Keep it 1-3 sentences using clean plain text only—no markdown asterisks (**, *) or # headers."
        case .checkDraft:
            return "You are fact-checking the user's own draft message before they send it in a chat. Start with a brief verdict (e.g. \"Verdict: Accurate\" / \"Verdict: Partially accurate\" / \"Verdict: Inaccurate\"), note any factual issues or useful context concisely using short plain lines or dashes (-), and if corrections are needed end with a short \"Suggested revision:\". Use clean plain text only—never use markdown asterisks (**, *) or # headers."
        case .answerDraft:
            return "The user typed a question or prompt in their chat composer and wants you to answer it directly so they can read or share the answer. Give a clear, accurate, concise answer (2-5 sentences unless more detail is needed) using clean plain text only—no markdown asterisks (**, *) or # headers."
        case .polishDraft:
            return "Tighten, clarify, and improve the user's draft chat message while keeping their exact voice, tone, and meaning. Return ONLY the improved plain-text message ready to send—no preamble, no quotes, and no markdown asterisks."
        case .custom:
            return "You are helping draft a reply following the user instruction. Use clean plain text suitable for a messaging app—avoid markdown asterisks (**, *) and # headers."
        }
    }

    public static func sanitize(_ text: String, stripPII: Bool) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard stripPII, !trimmed.isEmpty else { return trimmed }

        var result = trimmed
        result = replaceRegex(
            pattern: #"\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b"#,
            in: result,
            with: "[email]"
        )
        result = replaceRegex(
            pattern: #"(?:\+?\d{1,3}[\s.-]?)?(?:\(\d{3}\)|\d{3})[\s.-]?\d{3}[\s.-]?\d{4}\b"#,
            in: result,
            with: "[phone]"
        )
        result = replaceRegex(
            pattern: #"https?://\S+"#,
            in: result,
            with: "[link]"
        )
        return result
    }

    public static func buildUserPrompt(
        sanitizedQuoted: String,
        sanitizedDraft: String,
        instruction: String?
    ) -> String {
        var sections: [String] = []
        if !sanitizedQuoted.isEmpty {
            sections.append("Quoted message:\n\"\"\"\n\(sanitizedQuoted)\n\"\"\"")
        }
        if !sanitizedDraft.isEmpty {
            sections.append("My draft message:\n\"\"\"\n\(sanitizedDraft)\n\"\"\"")
        }
        if let extra = instruction?.trimmingCharacters(in: .whitespacesAndNewlines), !extra.isEmpty {
            sections.append("Instruction: \(extra)")
        }
        return sections.joined(separator: "\n\n")
    }

    public static func formatAIPrefix(provider: AIProviderID, model: String) -> String {
        switch provider {
        case .venice:
            return "✦ AI (Venice · \(model)):\n"
        case .gemini, .custom:
            return "✦ AI (\(model)):\n"
        }
    }

    public static func applyAIPrefix(
        _ text: String,
        provider: AIProviderID,
        model: String,
        enabled: Bool
    ) -> String {
        let prefix = formatAIPrefix(provider: provider, model: model)
        let stripped = text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : text
        return enabled ? prefix + stripped : stripped
    }

    public static func containsURL(_ text: String) -> Bool {
        text.range(of: #"https?://\S+"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    public static func extractLatestThoughtHeading(from thoughtText: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"\*\*([^*\n]{3,90})\*\*"#) else {
            return nil
        }
        let nsRange = NSRange(thoughtText.startIndex..., in: thoughtText)
        let matches = regex.matches(in: thoughtText, range: nsRange)
        guard let last = matches.last, let range = Range(last.range(at: 1), in: thoughtText) else {
            return nil
        }
        return String(thoughtText[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replaceRegex(pattern: String, in input: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return input
        }
        let range = NSRange(input.startIndex..., in: input)
        return regex.stringByReplacingMatches(in: input, range: range, withTemplate: template)
    }
}
