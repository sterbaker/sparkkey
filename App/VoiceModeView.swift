import SwiftUI
import AICore
#if canImport(UIKit)
import UIKit
#endif

@MainActor
final class VoiceModeViewModel: ObservableObject {
    struct TranscriptEntry: Identifiable {
        let id = UUID()
        let role: String
        var text: String
    }

    @Published var isConnected = false
    @Published var isConnecting = false
    @Published var statusText = "Tap the orb to start Gemini 3.8 Live"
    @Published var entries: [TranscriptEntry] = []
    @Published var errorMessage: String?
    @Published var handoffSent = false

    private let store: SharedConfigStore
    private let liveSession = GeminiLiveSession()
    private let audioEngine = VoiceAudioEngine()
    private var eventTask: Task<Void, Never>?

    init(store: SharedConfigStore) {
        self.store = store
    }

    var latestAssistantText: String? {
        entries.last(where: { $0.role == "AI" })?.text
    }

    func toggle() {
        if isConnected || isConnecting {
            stop()
        } else {
            start()
        }
    }

    func start() {
        let cfg = store.loadConfig()
        guard let apiKey = store.apiKey(for: .gemini), !apiKey.isEmpty else {
            errorMessage = "Add your Gemini API key in Keys & Models to use Gemini 3.8 Live Voice Mode."
            return
        }

        errorMessage = nil
        handoffSent = false
        isConnecting = true
        statusText = "Connecting to \(cfg.voiceModel)…"

        eventTask = Task {
            do {
                let stream = try await liveSession.connect(
                    apiKey: apiKey,
                    mode: .voiceAgent(
                        model: cfg.voiceModel,
                        systemInstruction: "You are a concise, sharp, helpful voice assistant built into SparkKey. Keep answers conversational, accurate, and brief."
                    )
                )

                for await event in stream {
                    switch event {
                    case .setupComplete:
                        self.isConnecting = false
                        self.isConnected = true
                        self.statusText = "Listening — speak naturally"
                        try self.audioEngine.start(enablePlayback: true) { [weak self] pcm in
                            guard let self else { return }
                            Task { try? await self.liveSession.sendAudioChunk(pcm) }
                        }

                    case .audioChunk(let pcm24k):
                        self.statusText = "Speaking…"
                        self.audioEngine.enqueuePlaybackPCM24k(pcm24k)

                    case .inputTranscript(let text, _):
                        self.appendTranscript(role: "You", chunk: text)

                    case .outputTranscript(let text):
                        self.appendTranscript(role: "AI", chunk: text)

                    case .interrupted:
                        self.audioEngine.clearPlayback()
                        self.statusText = "Listening…"

                    case .turnComplete:
                        self.statusText = "Listening…"

                    case .closed(let reason):
                        if let reason, !reason.isEmpty {
                            self.errorMessage = reason
                        }
                        self.stop()
                    }
                }
            } catch {
                self.errorMessage = error.localizedDescription
                self.stop()
            }
        }
    }

    func stop() {
        eventTask?.cancel()
        eventTask = nil
        audioEngine.stop()
        Task { await liveSession.disconnect() }
        isConnecting = false
        isConnected = false
        statusText = "Tap the orb to start Gemini 3.8 Live"
    }

    func sendLatestToKeyboard() {
        guard let reply = latestAssistantText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !reply.isEmpty else { return }
        let cfg = store.loadConfig()
        let formatted = PromptBuilder.applyAIPrefix(
            reply,
            provider: .gemini,
            model: cfg.voiceModel,
            enabled: cfg.includeAILabel
        )
        store.setPendingVoiceHandoff(formatted)
        #if canImport(UIKit)
        UIPasteboard.general.string = formatted
        #endif
        handoffSent = true
    }

    private func appendTranscript(role: String, chunk: String) {
        if let lastIdx = entries.indices.last, entries[lastIdx].role == role {
            entries[lastIdx].text += chunk
        } else {
            entries.append(TranscriptEntry(role: role, text: chunk))
        }
    }
}

struct VoiceModeView: View {
    @StateObject private var vm: VoiceModeViewModel
    @EnvironmentObject private var router: AppRouter

    init(store: SharedConfigStore) {
        _vm = StateObject(wrappedValue: VoiceModeViewModel(store: store))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Spacer(minLength: 12)

                Button(action: vm.toggle) {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: vm.isConnected
                                        ? [.blue, .purple]
                                        : [.gray.opacity(0.25), .gray.opacity(0.15)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 132, height: 132)
                            .shadow(color: vm.isConnected ? .purple.opacity(0.35) : .clear, radius: 22)

                        Image(systemName: vm.isConnected ? "waveform" : "mic.fill")
                            .font(.system(size: 42, weight: .semibold))
                            .foregroundStyle(vm.isConnected ? .white : .primary)
                    }
                }
                .buttonStyle(.plain)

                Text(vm.statusText)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

                if let error = vm.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(vm.entries) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.role)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(entry.role == "AI" ? .blue : .secondary)
                                Text(entry.text)
                                    .font(.body)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(.horizontal)
                }

                if vm.latestAssistantText != nil {
                    Button {
                        vm.sendLatestToKeyboard()
                    } label: {
                        Label(
                            vm.handoffSent ? "Ready in Keyboard & Copied!" : "Send Last Answer to Keyboard",
                            systemImage: vm.handoffSent ? "checkmark.circle.fill" : "arrow.uturn.left.circle.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal)
                }
            }
            .padding(.bottom, 16)
            .navigationTitle("Voice Mode")
            .onChange(of: router.autoStartVoiceToken) { _, token in
                if token != nil && !vm.isConnected && !vm.isConnecting {
                    vm.start()
                }
            }
            .onDisappear {
                vm.stop()
            }
        }
    }
}
