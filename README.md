# SparkKey — Universal Privacy-First AI Keyboard & Voice Mode for iOS

Universal iOS AI Keyboard + Gemini 3.8 Live Voice Mode + Gemini 3.5 Smart Dictate sharing the same BYOK (Bring Your Own Key) architecture as [signal-ai](https://github.com/sterbaker/signal-ai).

Works inside **official Signal**, iMessage, WhatsApp, Slack, Mail, and any iOS text field—without breaking Signal push notifications or exposing your chat history.

## Features

- **Universal AI Keyboard Extension (`KeyboardExtension/`):**
  - Defaults to a compact **AI Deck** with 1-tap toggle (`ABC` / `AI Deck`) to a built-in **QWERTY** keyboard (which also keeps a 1-line **✦ AI** hint strip docked on top).
  - **Context-aware actions:**
    - When you have typed a draft: **Fact-check my draft** (private, non-destructive card with **Append to Draft** / **Replace** / **Copy**), **Answer my question**, **Polish draft**, **Answer clipboard**.
    - When your box is empty: **Answer clipboard**, **Fact-check clipboard**, **Explain simply**, **Witty reply**.
  - **Live Activity Swimlane:** Streams Gemini Interactions API (`stream: true`, `store: false`, `thinking_summaries: "auto"`, Google Search & URL context grounding) with live thought summaries, search queries, sources, and **■ Stop** cancellation.
  - **AI Attribution:** Prefixes AI-authored replies with `✦ AI (<model>):` (toggleable in one tap).
- **Voice Mode & Smart Dictate (`App/`):**
  - **Gemini 3.8 Live (`gemini-3.8-live`)** bidirectional audio voice mode (16 kHz PCM capture, 24 kHz PCM playback, live barge-in interruption, live transcripts, 1-tap **Send Last Answer to Keyboard**).
  - **Gemini 3.5 Smart Dictate (`gemini-3.5-transcribe-live`, `mode: "smart"`)** live transcription with filler removal & self-correction cleanup, handed straight back to the keyboard via shared App Group.
  - **Action Button / Siri / Back-Tap `AppIntents`:** Bind *"Start SparkKey Voice Mode"* or *"Dictate with SparkKey"* directly to your iPhone Action Button or Back Tap.
- **Pluggable BYOK Providers & Shared iOS Keychain (`Packages/AICore/`):**
  - **Gemini API** (Interactions v1, `store: false`, `gemini-4-hydrogen` / `argon` / `neon` / `gemini-3.5-flash-lite`)
  - **Venice.ai** (OpenAI-compatible zero-retention API)
  - **Custom OpenAI-compatible** (e.g., Ollama / self-hosted endpoint)
  - Keys are stored in iOS Keychain (`kSecAttrAccessibleAfterFirstUnlock`) and shared securely between the app and keyboard extension.

## Building & Installing on iPhone (Xcode)

1. Install **Xcode** from the Mac App Store (and optionally `brew install xcodegen`).
2. Generate the Xcode project:
   ```bash
   cd /Users/stbaker/Documents/agy/ai-keyboard
   xcodegen generate
   open SparkKey.xcodeproj
   ```
   *(Without `xcodegen`: create a new iOS App in Xcode, add a Keyboard Extension target, add `Packages/AICore` as a local Swift package, and drop `App/` and `KeyboardExtension/` into the two targets.)*
3. In Xcode **Signing & Capabilities** for **both** `SparkKeyApp` and `SparkKeyKeyboard`:
   - Select your Apple Developer Team.
   - Update the **Bundle ID**, **App Group** (`group.com.sparkkey.aikeyboard` — also update `SharedAppGroup.suiteName` in `Packages/AICore/Sources/AICore/ConfigStore.swift` if you change it), and **Keychain Sharing** group to match your team.
4. Connect your iPhone and press **▶ Run**.
5. On iPhone:
   - Open **SparkKey → Keys & Models** and save your Gemini or Venice.ai API key.
   - Open **iOS Settings → General → Keyboard → Keyboards → Add New Keyboard → SparkKey → Allow Full Access**.
   - Optional: **iOS Settings → Action Button → Shortcut → Start SparkKey Voice Mode**.

## Running Shared `AICore` Verification Tests on macOS

```bash
swift run --package-path Packages/AICore AICoreCheck
```
