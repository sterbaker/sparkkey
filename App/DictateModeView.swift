import SwiftUI
import AICore
#if canImport(UIKit)
import UIKit
#endif

@MainActor
final class DictateViewModel: ObservableObject {
    @Published var isRecording = false
    @Published var finalizedText = ""
    @Published var interimText = ""
    @Published var errorMessage: String?
    @Published var sentToKeyboard = false

    private let store: SharedConfigStore
    private let liveSession = GeminiLiveSession()
    private let audioEngine = VoiceAudioEngine()
    private var eventTask: Task<Void, Never>?

    init(store: SharedConfigStore) {
        self.store = store
    }

    var combinedText: String {
        [finalizedText, interimText]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        let cfg = store.loadConfig()
        guard let apiKey = store.apiKey(for: .gemini), !apiKey.isEmpty else {
            errorMessage = "Add your Gemini API key in Keys & Models to use Smart Dictate."
            return
        }

        errorMessage = nil
        sentToKeyboard = false
        interimText = ""
        isRecording = true

        eventTask = Task {
            do {
                let stream = try await liveSession.connect(
                    apiKey: apiKey,
                    mode: .smartTranscribe(model: cfg.transcribeModel)
                )

                for await event in stream {
                    switch event {
                    case .setupComplete:
                        try self.audioEngine.start(enablePlayback: false) { [weak self] pcm in
                            guard let self else { return }
                            Task { try? await self.liveSession.sendAudioChunk(pcm) }
                        }

                    case .inputTranscript(let text, let isFinal):
                        if isFinal {
                            let sep = self.finalizedText.isEmpty ? "" : " "
                            self.finalizedText += sep + text.trimmingCharacters(in: .whitespacesAndNewlines)
                            self.interimText = ""
                        } else {
                            self.interimText = text
                        }

                    case .closed(let reason):
                        if let reason, !reason.isEmpty, self.isRecording {
                            self.errorMessage = reason
                        }
                        self.isRecording = false

                    default:
                        break
                    }
                }
            } catch {
                self.errorMessage = error.localizedDescription
                self.stopRecording()
            }
        }
    }

    func stopRecording() {
        audioEngine.stop()
        isRecording = false
        Task {
            try? await liveSession.sendAudioStreamEnd()
            try? await Task.sleep(for: .milliseconds(350))
            await liveSession.disconnect()
            eventTask?.cancel()
            eventTask = nil
        }
    }

    func handoffToKeyboard() {
        let text = combinedText
        guard !text.isEmpty else { return }
        store.setPendingVoiceHandoff(text)
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #endif
        sentToKeyboard = true
    }
}

struct DictateModeView: View {
    @StateObject private var vm: DictateViewModel
    @EnvironmentObject private var router: AppRouter

    init(store: SharedConfigStore) {
        _vm = StateObject(wrappedValue: DictateViewModel(store: store))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Gemini 3.5 Smart Dictate cleans up filler words and self-corrections live, then hands text straight back to your keyboard.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                TextEditor(text: $vm.finalizedText)
                    .frame(minHeight: 160)
                    .padding(10)
                    .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(alignment: .bottomLeading) {
                        if !vm.interimText.isEmpty {
                            Text(vm.interimText)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(10)
                        }
                    }
                    .padding(.horizontal)

                if let error = vm.errorMessage {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                }

                HStack(spacing: 12) {
                    Button(action: vm.toggleRecording) {
                        Label(
                            vm.isRecording ? "Stop Dictating" : "Start Dictating",
                            systemImage: vm.isRecording ? "stop.circle.fill" : "mic.circle.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(vm.isRecording ? .red : .blue)

                    if !vm.combinedText.isEmpty {
                        Button {
                            vm.handoffToKeyboard()
                        } label: {
                            Label(
                                vm.sentToKeyboard ? "Sent!" : "Use in Keyboard",
                                systemImage: vm.sentToKeyboard ? "checkmark" : "keyboard"
                            )
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal)

                Spacer()
            }
            .padding(.top, 12)
            .navigationTitle("Smart Dictate")
            .onChange(of: router.autoStartDictateToken) { _, token in
                if token != nil && !vm.isRecording {
                    vm.startRecording()
                }
            }
            .onDisappear {
                if vm.isRecording {
                    vm.stopRecording()
                }
            }
        }
    }
}
