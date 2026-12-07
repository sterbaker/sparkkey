import SwiftUI
import AICore

struct KeyboardRootView: View {
    @ObservedObject var vm: KeyboardViewModel
    let needsGlobeKey: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Top mode / utility bar
            HStack(spacing: 8) {
                Button(action: vm.toggleLayout) {
                    HStack(spacing: 4) {
                        Image(systemName: vm.layoutMode == .aiDeck ? "keyboard" : "sparkles")
                            .font(.caption.weight(.semibold))
                        Text(vm.layoutMode == .aiDeck ? "ABC" : "AI Deck")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)

                Text("✦ \(vm.config.activeModelName)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                if vm.config.provider != .custom {
                    Button {
                        vm.useWebSearch.toggle()
                    } label: {
                        Text(vm.useWebSearch ? "🌐 Web" : "Web Off")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(vm.useWebSearch ? Color.accentColor : Color.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(.secondary.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    vm.openHost("dictate")
                } label: {
                    Image(systemName: "mic.fill")
                        .font(.caption.weight(.semibold))
                        .padding(6)
                        .background(.secondary.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Smart Dictate")

                Button {
                    vm.openHost("voice")
                } label: {
                    Image(systemName: "waveform")
                        .font(.caption.weight(.semibold))
                        .padding(6)
                        .background(Color.purple.opacity(0.16), in: Circle())
                        .foregroundStyle(.purple)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Gemini Live Voice Mode")

                if needsGlobeKey {
                    Button(action: vm.nextKeyboard) {
                        Image(systemName: "globe")
                            .font(.caption.weight(.semibold))
                            .padding(6)
                            .background(.secondary.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next Keyboard")
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 6)

            if let handoff = vm.pendingVoiceHandoff {
                HStack(spacing: 8) {
                    Text("🎙️ \"\(handoff)\"")
                        .font(.caption)
                        .lineLimit(1)
                    Spacer()
                    Button("Insert") {
                        vm.insertPendingVoiceHandoff()
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)

                    Button("✕") {
                        vm.dismissPendingVoiceHandoff()
                    }
                    .font(.caption)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.accentColor.opacity(0.12))
            }

            if vm.layoutMode == .aiDeck {
                AIDeckView(vm: vm)
            } else {
                QwertyKeyboardView(vm: vm)
            }
        }
        .background(Color(uiColor: .secondarySystemBackground))
    }
}
