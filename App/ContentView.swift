import SwiftUI
import AICore

struct ContentView: View {
    let store: SharedConfigStore
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        TabView(selection: $router.selectedTab) {
            VoiceModeView(store: store)
                .tabItem {
                    Label("Voice", systemImage: "waveform.circle.fill")
                }
                .tag(AppRouter.Tab.voice)

            DictateModeView(store: store)
                .tabItem {
                    Label("Dictate", systemImage: "mic.fill")
                }
                .tag(AppRouter.Tab.dictate)

            SettingsView(store: store)
                .tabItem {
                    Label("Keys & Models", systemImage: "key.fill")
                }
                .tag(AppRouter.Tab.settings)

            SetupGuideView()
                .tabItem {
                    Label("Setup", systemImage: "keyboard.fill")
                }
                .tag(AppRouter.Tab.setup)
        }
    }
}

struct SetupGuideView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("1. Enable Universal AI Keyboard") {
                    Label("Open iOS Settings → General → Keyboard → Keyboards", systemImage: "1.circle.fill")
                    Label("Tap Add New Keyboard… → SparkKey", systemImage: "2.circle.fill")
                    Label("Tap SparkKey → Enable Allow Full Access (needed only to reach Gemini / Venice.ai APIs)", systemImage: "3.circle.fill")
                }

                Section("2. How to Use in Signal, iMessage, or Any App") {
                    Label("Tap the 🌐 Globe key to flip into the compact AI Deck (or tap ABC for full QWERTY + AI strip).", systemImage: "globe")
                    Label("Start typing a draft, then tap Fact-check my draft to privately verify before sending.", systemImage: "checkmark.shield")
                    Label("Copy any Signal message and tap Answer Clipboard or Fact-check Clipboard.", systemImage: "doc.on.clipboard")
                    Label("Tap 🎙️ inside the keyboard to jump into Smart Dictate or Gemini 3.8 Live Voice Mode.", systemImage: "mic")
                }

                Section("3. Bind iPhone Action Button / Back Tap") {
                    Label("iOS Settings → Action Button → Shortcut → \"Start SparkKey Voice Mode\"", systemImage: "button.horizontal.top.press")
                    Label("Or Settings → Accessibility → Touch → Back Tap → \"Dictate with SparkKey\"", systemImage: "hand.tap")
                }

                Section("Privacy Guarantee") {
                    Text("SparkKey never logs keystrokes, never reads your chat history, and sends requests to Gemini with store: false (stateless) or Venice.ai directly from your device using your own API key stored in iOS Keychain.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("SparkKey Setup")
        }
    }
}
