import SwiftUI
import AICore

struct SettingsView: View {
    let store: SharedConfigStore

    @State private var config: AIConfig = .default
    @State private var geminiKeyInput = ""
    @State private var veniceKeyInput = ""
    @State private var customKeyInput = ""
    @State private var hasGeminiKey = false
    @State private var hasVeniceKey = false
    @State private var hasCustomKey = false
    @State private var saveBanner: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Active Provider") {
                    Picker("Provider", selection: $config.provider) {
                        ForEach(AIProviderID.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if config.provider == .gemini {
                    Section("Gemini API (Interactions v1 · store: false)") {
                        Picker("Model", selection: $config.geminiModel) {
                            ForEach(AIModelOption.geminiOptions) { opt in
                                Text(opt.label).tag(opt.id)
                            }
                        }

                        SecureField(
                            hasGeminiKey ? "•••••••• (stored in iOS Keychain)" : "Paste Gemini API key",
                            text: $geminiKeyInput
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        if hasGeminiKey {
                            Button("Clear Saved Gemini Key", role: .destructive) {
                                store.clearAPIKey(for: .gemini)
                                hasGeminiKey = false
                            }
                        }

                        Toggle("Google Search & URL Context by default", isOn: $config.geminiUseSearch)
                    }
                }

                if config.provider == .venice {
                    Section("Venice.ai (Zero-Retention)") {
                        TextField("Model ID", text: $config.veniceModel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        TextField("Base URL", text: $config.veniceBaseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        SecureField(
                            hasVeniceKey ? "•••••••• (stored in iOS Keychain)" : "Paste Venice.ai API key",
                            text: $veniceKeyInput
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        if hasVeniceKey {
                            Button("Clear Saved Venice Key", role: .destructive) {
                                store.clearAPIKey(for: .venice)
                                hasVeniceKey = false
                            }
                        }

                        Toggle("Enable Venice web search by default", isOn: $config.veniceUseWebSearch)
                    }
                }

                if config.provider == .custom {
                    Section("Custom OpenAI-Compatible Endpoint") {
                        TextField("Base URL", text: $config.customBaseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        TextField("Model", text: $config.customModel)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        SecureField(
                            hasCustomKey ? "•••••••• (stored in iOS Keychain)" : "API key (optional)",
                            text: $customKeyInput
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    }
                }

                Section("Privacy & Attribution") {
                    Toggle("Prefix AI replies with \"✦ AI (model):\"", isOn: $config.includeAILabel)
                    Toggle("Redact emails, phones & URLs before sending", isOn: $config.stripPII)
                }

                Section("Voice Mode Models (Gemini Live)") {
                    Picker("Voice Agent", selection: $config.voiceModel) {
                        Text("Gemini 3.8 Live (Fast)").tag("gemini-3.8-live")
                        Text("Gemini 3.8 Live Extended Thinking").tag("gemini-3.8-live-extended-thinking")
                    }
                    Text("Smart Dictate: \(config.transcribeModel)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button("Save Settings") {
                        saveAll()
                    }
                    .frame(maxWidth: .infinity)
                    .fontWeight(.semibold)

                    if let saveBanner {
                        Text(saveBanner)
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                }
            }
            .navigationTitle("Keys & Models")
            .onAppear(perform: reload)
        }
    }

    private func reload() {
        config = store.loadConfig()
        hasGeminiKey = store.hasAPIKey(for: .gemini)
        hasVeniceKey = store.hasAPIKey(for: .venice)
        hasCustomKey = store.hasAPIKey(for: .custom)
    }

    private func saveAll() {
        store.saveConfig(config)
        do {
            if !geminiKeyInput.isEmpty {
                try store.saveAPIKey(geminiKeyInput, for: .gemini)
                geminiKeyInput = ""
            }
            if !veniceKeyInput.isEmpty {
                try store.saveAPIKey(veniceKeyInput, for: .venice)
                veniceKeyInput = ""
            }
            if !customKeyInput.isEmpty {
                try store.saveAPIKey(customKeyInput, for: .custom)
                customKeyInput = ""
            }
            reload()
            saveBanner = "Saved to iOS Keychain & shared with SparkKey Keyboard."
        } catch {
            saveBanner = "Error saving key: \(error.localizedDescription)"
        }
    }
}
