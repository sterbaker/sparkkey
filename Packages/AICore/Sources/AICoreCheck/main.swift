import Foundation
import AICore

@main
struct AICoreCheck {
    static func assertEq<T: Equatable>(_ a: T, _ b: T, _ name: String) {
        if a != b {
            fputs("FAIL [\(name)]: expected \(b), got \(a)\n", stderr)
            exit(1)
        }
        print("PASS [\(name)]")
    }

    static func assertTrue(_ cond: Bool, _ name: String) {
        if !cond {
            fputs("FAIL [\(name)]\n", stderr)
            exit(1)
        }
        print("PASS [\(name)]")
    }

    static func main() throws {
        // 1. PII sanitization
        let sample = "Email alice@example.com or call (415) 555-1234 and see https://x.com/test/status/1"
        assertEq(PromptBuilder.sanitize(sample, stripPII: false), sample, "PII disabled preserves text")
        let redacted = PromptBuilder.sanitize(sample, stripPII: true)
        assertTrue(
            redacted.contains("[email]") && redacted.contains("[phone]") && redacted.contains("[link]")
                && !redacted.contains("alice@example.com") && !redacted.contains("555-1234"),
            "PII enabled redacts email, phone, and URL"
        )

        // 2. Attribution prefix idempotency
        let body = "Krypton is atomic number 36."
        let labeled = PromptBuilder.applyAIPrefix(body, provider: .gemini, model: "gemini-4-neon", enabled: true)
        assertEq(labeled, "✦ AI (gemini-4-neon):\nKrypton is atomic number 36.", "Gemini AI prefix")
        assertEq(
            PromptBuilder.applyAIPrefix(labeled, provider: .gemini, model: "gemini-4-neon", enabled: true),
            labeled,
            "Prefix idempotent"
        )
        assertEq(
            PromptBuilder.applyAIPrefix(labeled, provider: .gemini, model: "gemini-4-neon", enabled: false),
            body,
            "Prefix removal"
        )
        assertEq(
            PromptBuilder.applyAIPrefix(body, provider: .venice, model: "llama-3.3-70b", enabled: true),
            "✦ AI (Venice · llama-3.3-70b):\nKrypton is atomic number 36.",
            "Venice AI prefix"
        )

        // 3. SSE line parser
        var parser = SSELineParser()
        assertEq(parser.feed(line: "event: step.delta"), nil, "SSE event line buffered")
        assertEq(parser.feed(line: #"data: {"index":0}"#), nil, "SSE data line buffered")
        let sse = parser.feed(line: "")
        assertEq(sse, SSEEvent(event: "step.delta", data: #"{"index":0}"#), "SSE frame flushed on blank line")

        // 4. Gemini Interactions parser (thought, search, text, usage)
        let thoughtJSON = Data(#"{"index":0,"event_type":"step.delta","delta":{"type":"thought_summary","content":{"type":"text","text":"**Checking facts**\n\nLooking up Krypton."}}}"#.utf8)
        assertEq(
            GeminiInteractionsEventParser.parse(jsonData: thoughtJSON, model: "gemini-4-hydrogen"),
            .event(.thoughtDelta(index: 0, text: "**Checking facts**\n\nLooking up Krypton.")),
            "Gemini thought_summary parsed"
        )
        assertEq(
            PromptBuilder.extractLatestThoughtHeading(from: "**Checking facts**\n\nLooking up Krypton."),
            "Checking facts",
            "Thought heading extracted"
        )

        let searchJSON = Data(#"{"index":1,"event_type":"step.delta","delta":{"type":"google_search_call","arguments":{"queries":["krypton atomic number"]}}}"#.utf8)
        assertEq(
            GeminiInteractionsEventParser.parse(jsonData: searchJSON, model: "gemini-4-hydrogen"),
            .event(.searchCall(index: 1, queries: ["krypton atomic number"])),
            "Gemini google_search_call parsed"
        )

        let textJSON = Data(#"{"index":2,"event_type":"step.delta","delta":{"type":"text","text":"Yes, Krypton is element 36."}}"#.utf8)
        assertEq(
            GeminiInteractionsEventParser.parse(jsonData: textJSON, model: "gemini-4-hydrogen"),
            .textChunk(index: 2, text: "Yes, Krypton is element 36."),
            "Gemini text delta parsed"
        )

        let completedJSON = Data(#"{"event_type":"interaction.completed","interaction":{"usage":{"total_tokens":310,"total_thought_tokens":140,"total_output_tokens":42}}}"#.utf8)
        assertEq(
            GeminiInteractionsEventParser.parse(jsonData: completedJSON, model: "gemini-4-hydrogen"),
            .usage(AIUsageStats(totalTokens: 310, thoughtTokens: 140, outputTokens: 42)),
            "Gemini usage stats parsed"
        )

        // 5. Venice / OpenAI chunk parser
        let veniceJSON = Data(#"{"choices":[{"delta":{"reasoning_content":"Thinking...","content":"Answer"}}]}"#.utf8)
        let veniceChunk = OpenAIChatChunkParser.parse(jsonData: veniceJSON)
        assertEq(veniceChunk?.reasoning, "Thinking...", "Venice reasoning delta parsed")
        assertEq(veniceChunk?.content, "Answer", "Venice content delta parsed")

        // 6. Gemini Live WebSocket framing
        let setup = try GeminiLiveProtocol.setupMessage(mode: .smartTranscribe(model: "gemini-3.5-transcribe-live"))
        assertTrue(setup.contains("models/gemini-3.5-transcribe-live") && setup.contains("smart"), "Gemini Live smart transcribe setup")

        let voiceSetup = try GeminiLiveProtocol.setupMessage(mode: .voiceAgent(model: "gemini-3.8-live", systemInstruction: "Be concise."))
        assertTrue(voiceSetup.contains("models/gemini-3.8-live") && voiceSetup.contains("AUDIO"), "Gemini 3.8 Live voice setup")

        let audioSample = Data([0x01, 0x02, 0x03, 0x04])
        let frame = Data("""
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
        let liveEvents = GeminiLiveProtocol.parseServerFrame(frame)
        assertTrue(
            liveEvents.contains(.audioChunk(audioSample))
                && liveEvents.contains(.outputTranscript(text: "Hey there!"))
                && liveEvents.contains(.turnComplete),
            "Gemini Live multi-part server frame parsed"
        )

        print("All AICore checks passed!")
    }
}
