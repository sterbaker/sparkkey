import Foundation
import Testing
@testable import AICore

@Suite("AICore Unit Tests")
struct AICoreTests {
    @Test("PII sanitizer redacts emails, phones, and URLs only when enabled")
    func piiSanitization() {
        let sample = "Email me at alice@example.com or call (415) 555-1234 and check https://x.com/test/status/1"
        #expect(PromptBuilder.sanitize(sample, stripPII: false) == sample)

        let redacted = PromptBuilder.sanitize(sample, stripPII: true)
        #expect(redacted.contains("[email]"))
        #expect(redacted.contains("[phone]"))
        #expect(redacted.contains("[link]"))
        #expect(!redacted.contains("alice@example.com"))
        #expect(!redacted.contains("555-1234"))
        #expect(!redacted.contains("https://x.com"))
    }

    @Test("AI attribution prefix adds and strips idempotently")
    func attributionPrefix() {
        let body = "Krypton is atomic number 36."
        let labeled = PromptBuilder.applyAIPrefix(body, provider: .gemini, model: "gemini-4-neon", enabled: true)
        #expect(labeled == "✦ AI (gemini-4-neon):\nKrypton is atomic number 36.")

        let labeledAgain = PromptBuilder.applyAIPrefix(labeled, provider: .gemini, model: "gemini-4-neon", enabled: true)
        #expect(labeledAgain == labeled)

        let stripped = PromptBuilder.applyAIPrefix(labeled, provider: .gemini, model: "gemini-4-neon", enabled: false)
        #expect(stripped == body)

        let veniceLabeled = PromptBuilder.applyAIPrefix(body, provider: .venice, model: "llama-3.3-70b", enabled: true)
        #expect(veniceLabeled == "✦ AI (Venice · llama-3.3-70b):\nKrypton is atomic number 36.")
    }

    @Test("SSELineParser parses multi-line SSE frames cleanly")
    func sseLineParsing() {
        var parser = SSELineParser()
        #expect(parser.feed(line: "event: step.delta") == nil)
        #expect(parser.feed(line: #"data: {"index":0,"event_type":"step.delta"}"#) == nil)
        let evt = parser.feed(line: "")
        #expect(evt?.event == "step.delta")
        #expect(evt?.data == #"{"index":0,"event_type":"step.delta"}"#)
    }

    @Test("GeminiInteractionsEventParser parses thoughts, Google Search calls, text, and usage")
    func geminiEventParsing() throws {
        let thoughtJSON = Data(#"{"index":0,"event_type":"step.delta","delta":{"type":"thought_summary","content":{"type":"text","text":"**Checking facts**\n\nLooking up Krypton."}}}"#.utf8)
        let parsedThought = GeminiInteractionsEventParser.parse(jsonData: thoughtJSON, model: "gemini-4-hydrogen")
        #expect(parsedThought == .event(.thoughtDelta(index: 0, text: "**Checking facts**\n\nLooking up Krypton.")))
        #expect(PromptBuilder.extractLatestThoughtHeading(from: "**Checking facts**\n\nLooking up Krypton.") == "Checking facts")

        let searchJSON = Data(#"{"index":1,"event_type":"step.delta","delta":{"type":"google_search_call","arguments":{"queries":["krypton atomic number"]}}}"#.utf8)
        let parsedSearch = GeminiInteractionsEventParser.parse(jsonData: searchJSON, model: "gemini-4-hydrogen")
        #expect(parsedSearch == .event(.searchCall(index: 1, queries: ["krypton atomic number"])))

        let textJSON = Data(#"{"index":2,"event_type":"step.delta","delta":{"type":"text","text":"Yes, Krypton is element 36."}}"#.utf8)
        let parsedText = GeminiInteractionsEventParser.parse(jsonData: textJSON, model: "gemini-4-hydrogen")
        #expect(parsedText == .textChunk(index: 2, text: "Yes, Krypton is element 36."))

        let completedJSON = Data(#"{"event_type":"interaction.completed","interaction":{"usage":{"total_tokens":310,"total_thought_tokens":140,"total_output_tokens":42}}}"#.utf8)
        let parsedUsage = GeminiInteractionsEventParser.parse(jsonData: completedJSON, model: "gemini-4-hydrogen")
        #expect(parsedUsage == .usage(AIUsageStats(totalTokens: 310, thoughtTokens: 140, outputTokens: 42)))
    }

    @Test("OpenAI/Venice chunk parser extracts reasoning and content deltas")
    func openAIChunkParsing() {
        let json = Data(#"{"choices":[{"delta":{"reasoning_content":"Thinking...","content":"Answer"}}]}"#.utf8)
        let chunk = OpenAIChatChunkParser.parse(jsonData: json)
        #expect(chunk?.reasoning == "Thinking...")
        #expect(chunk?.content == "Answer")
    }

    @Test("GeminiLiveProtocol builds valid setup & parses multi-part server frames")
    func geminiLiveFraming() throws {
        let setup = try GeminiLiveProtocol.setupMessage(
            mode: .smartTranscribe(model: "gemini-3.5-transcribe-live")
        )
        #expect(setup.contains("models/gemini-3.5-transcribe-live"))
        #expect(setup.contains("smart"))

        let audioSample = Data([0x01, 0x02, 0x03, 0x04])
        let serverFrame = Data("""
        {
          "serverContent": {
            "modelTurn": {
              "parts": [
                { "inlineData": { "mimeType": "audio/pcm;rate=24000", "data": "\(audioSample.base64EncodedString())" } }
              ]
            },
            "outputTranscription": { "text": "Hey there!" },
            "turnComplete": true
          }
        }
        """.utf8)

        let events = GeminiLiveProtocol.parseServerFrame(serverFrame)
        #expect(events.contains(.audioChunk(audioSample)))
        #expect(events.contains(.outputTranscript(text: "Hey there!")))
        #expect(events.contains(.turnComplete))
    }
}
