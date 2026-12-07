import SwiftUI
import AICore

struct AIDeckView: View {
    @ObservedObject var vm: KeyboardViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !vm.hasAPIKey {
                    HStack {
                        Text("Add your Gemini or Venice.ai key in SparkKey.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Settings") {
                            vm.openHost("settings")
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    }
                    .padding(10)
                    .background(.background, in: RoundedRectangle(cornerRadius: 10))
                }

                // Custom prompt bar (tap to type in built-in QWERTY)
                HStack(spacing: 6) {
                    Button {
                        vm.isEditingCustomPrompt = true
                        vm.layoutMode = .qwerty
                    } label: {
                        HStack {
                            Text(
                                vm.customPrompt.isEmpty
                                    ? "Tap to type a custom AI prompt…"
                                    : vm.customPrompt
                            )
                            .font(.caption)
                            .foregroundStyle(vm.customPrompt.isEmpty ? .secondary : .primary)
                            .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(.background, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)

                    if vm.isLoading {
                        Button {
                            vm.stopStreaming()
                        } label: {
                            Text("■ Stop")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.red)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            vm.runCustomPrompt()
                        } label: {
                            Text("Ask")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Draft Actions (reads active Signal/iMessage text box)
                VStack(alignment: .leading, spacing: 6) {
                    Text(vm.currentDraft.isEmpty ? "On Copied Message (Clipboard)" : "On Your Current Draft")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if !vm.currentDraft.isEmpty {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                            deckButton("Fact-check my draft", icon: "checkmark.shield", tint: .blue) {
                                vm.runOnDraft(preset: .checkDraft, mode: .review)
                            }
                            deckButton("Answer my question", icon: "sparkles", tint: .purple) {
                                vm.runOnDraft(preset: .answerDraft, mode: .insert)
                            }
                            deckButton("Polish draft", icon: "wand.and.stars", tint: .teal) {
                                vm.runOnDraft(preset: .polishDraft, mode: .polish)
                            }
                            deckButton("Answer clipboard", icon: "doc.on.clipboard", tint: .indigo) {
                                vm.runOnClipboard(preset: .answer, mode: .insert)
                            }
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                            deckButton("Answer clipboard", icon: "sparkles", tint: .blue) {
                                vm.runOnClipboard(preset: .answer, mode: .insert)
                            }
                            deckButton("Fact-check clipboard", icon: "checkmark.shield", tint: .green) {
                                vm.runOnClipboard(preset: .factCheck, mode: .review)
                            }
                            deckButton("Explain simply", icon: "lightbulb", tint: .orange) {
                                vm.runOnClipboard(preset: .explain, mode: .insert)
                            }
                            deckButton("Witty reply", icon: "flame", tint: .purple) {
                                vm.runOnClipboard(preset: .witty, mode: .insert)
                            }
                        }
                    }
                }

                // Live Thought & Search Swimlane
                if vm.isLoading || !vm.steps.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            vm.swimlaneExpanded.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(vm.isLoading ? Color.accentColor : Color.green)
                                    .frame(width: 7, height: 7)
                                Text(vm.statusLabel.isEmpty ? "Thought process" : vm.statusLabel)
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Image(systemName: vm.swimlaneExpanded ? "chevron.down" : "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)

                        if vm.swimlaneExpanded {
                            ForEach(vm.steps) { step in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(stepTitle(for: step))
                                        .font(.caption2.weight(.semibold))
                                    if !step.thoughtText.isEmpty {
                                        Text(step.thoughtText)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(4)
                                    }
                                    if !step.queries.isEmpty {
                                        Text("🔍 " + step.queries.joined(separator: " · "))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.leading, 10)
                                .overlay(alignment: .leading) {
                                    Rectangle()
                                        .fill(Color.secondary.opacity(0.3))
                                        .frame(width: 2)
                                }
                            }
                        }
                    }
                    .padding(9)
                    .background(.background, in: RoundedRectangle(cornerRadius: 10))
                }

                // Live streaming text preview
                if vm.isLoading && !vm.streamingText.isEmpty {
                    Text(vm.streamingText + " ▍")
                        .font(.caption)
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.background, in: RoundedRectangle(cornerRadius: 10))
                }

                // Non-destructive Private Fact-Check Card (Append / Replace / Copy)
                if !vm.isLoading && !vm.reviewResult.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("✓ Private Fact-Check")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Spacer()
                            Button("Dismiss") {
                                vm.reviewResult = ""
                            }
                            .font(.caption2)
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }

                        Text(vm.reviewResult)
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            Button("Copy") {
                                vm.copyReview()
                            }
                            .font(.caption2.weight(.medium))
                            .buttonStyle(.bordered)
                            .controlSize(.mini)

                            if !vm.currentDraft.isEmpty {
                                Button("Replace") {
                                    vm.replaceDraftWithReview()
                                }
                                .font(.caption2.weight(.medium))
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }

                            Spacer()

                            Button(vm.currentDraft.isEmpty ? "Insert" : "Append to Draft") {
                                vm.appendReviewToDraft()
                            }
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        }
                    }
                    .padding(10)
                    .background(.background, in: RoundedRectangle(cornerRadius: 10))
                }

                if let error = vm.errorMessage {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                }

                // Attribution toggle after insert
                if !vm.isLoading && !vm.lastRawReply.isEmpty && vm.reviewResult.isEmpty {
                    HStack {
                        Button {
                            vm.toggleAttributionOnLastReply()
                        } label: {
                            Label(
                                vm.includeAILabel ? "✦ AI label: On" : "✦ AI label: Off",
                                systemImage: vm.includeAILabel ? "checkmark.square.fill" : "square"
                            )
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button("Settings ⚙") {
                            vm.openHost("settings")
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .frame(height: 248)
    }

    private func deckButton(
        _ title: String,
        icon: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(.background, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(vm.isLoading)
    }

    private func stepTitle(for step: KeyboardViewModel.SwimlaneStep) -> String {
        switch step.stepType {
        case .thought:
            if let heading = PromptBuilder.extractLatestThoughtHeading(from: step.thoughtText) {
                return "🧠 \(heading)"
            }
            return step.status == .running ? "🧠 Thinking…" : "🧠 Thought summary"
        case .googleSearchCall:
            return "🔍 Google Search"
        case .googleSearchResult:
            return "📄 Search results (\(step.sources.count))"
        case .urlContextCall:
            return "🌐 Reading URL"
        case .urlContextResult:
            return "✓ URL loaded"
        default:
            return step.label ?? "Step"
        }
    }
}
