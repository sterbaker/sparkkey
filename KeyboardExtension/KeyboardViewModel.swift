import Foundation
import SwiftUI
import UIKit
import AICore

@MainActor
final class KeyboardViewModel: ObservableObject {
    enum LayoutMode: String {
        case aiDeck
        case qwerty
    }

    enum ActionMode {
        case insert
        case review
        case polish
    }

    struct SwimlaneStep: Identifiable {
        var id: Int { index }
        let index: Int
        let stepType: AIStreamStepType
        let label: String?
        var status: Status = .running
        let startedAt: Date = Date()
        var endedAt: Date?
        var thoughtText: String = ""
        var queries: [String] = []
        var urls: [String] = []
        var sources: [AISearchSource] = []

        enum Status {
            case running, done, error
        }
    }

    @Published var layoutMode: LayoutMode = .aiDeck
    @Published var config: AIConfig = .default
    @Published var hasAPIKey = false
    @Published var currentDraft = ""
    @Published var pendingVoiceHandoff: String?

    @Published var customPrompt = ""
    @Published var isEditingCustomPrompt = false
    @Published var useWebSearch = true
    @Published var includeAILabel = true

    @Published var isLoading = false
    @Published var statusLabel = ""
    @Published var steps: [SwimlaneStep] = []
    @Published var swimlaneExpanded = true
    @Published var streamingText = ""
    @Published var reviewResult = ""
    @Published var lastRawReply = ""
    @Published var lastMeta: AIAskResponse?
    @Published var errorMessage: String?

    private let store: SharedConfigStore
    private let client = AIClient()
    private var streamTask: Task<Void, Never>?
    private var activeMode: ActionMode = .insert

    let readDraftText: () -> String
    let insertText: (String) -> Void
    let replaceDraftText: (String) -> Void
    let appendToDraftText: (String) -> Void
    let deleteBackward: () -> Void
    let nextKeyboard: () -> Void
    let openHostURL: (URL) -> Void

    init(
        store: SharedConfigStore,
        readDraftText: @escaping () -> String,
        insertText: @escaping (String) -> Void,
        replaceDraftText: @escaping (String) -> Void,
        appendToDraftText: @escaping (String) -> Void,
        deleteBackward: @escaping () -> Void,
        nextKeyboard: @escaping () -> Void,
        openHostURL: @escaping (URL) -> Void
    ) {
        self.store = store
        self.readDraftText = readDraftText
        self.insertText = insertText
        self.replaceDraftText = replaceDraftText
        self.appendToDraftText = appendToDraftText
        self.deleteBackward = deleteBackward
        self.nextKeyboard = nextKeyboard
        self.openHostURL = openHostURL
        refreshContext()
    }

    func refreshContext() {
        let cfg = store.loadConfig()
        self.config = cfg
        self.hasAPIKey = store.hasAPIKey(for: cfg.provider) || cfg.provider == .custom
        self.includeAILabel = cfg.includeAILabel
        self.useWebSearch = cfg.provider == .gemini ? cfg.geminiUseSearch : cfg.veniceUseWebSearch
        self.currentDraft = readDraftText()
        self.pendingVoiceHandoff = store.peekPendingVoiceHandoff()
    }

    func toggleLayout() {
        layoutMode = (layoutMode == .aiDeck) ? .qwerty : .aiDeck
    }

    func typeKey(_ char: String) {
        if isEditingCustomPrompt {
            customPrompt.append(char)
        } else {
            insertText(char)
            currentDraft = readDraftText()
        }
    }

    func handleBackspace() {
        if isEditingCustomPrompt {
            if !customPrompt.isEmpty {
                customPrompt.removeLast()
            }
        } else {
            deleteBackward()
            currentDraft = readDraftText()
        }
    }

    func handleReturn() {
        if isEditingCustomPrompt {
            isEditingCustomPrompt = false
            layoutMode = .aiDeck
            runCustomPrompt()
        } else {
            insertText("\n")
            currentDraft = readDraftText()
        }
    }

    func insertPendingVoiceHandoff() {
        guard let text = store.consumePendingVoiceHandoff() else { return }
        appendToDraftText(text)
        pendingVoiceHandoff = nil
        currentDraft = readDraftText()
    }

    func dismissPendingVoiceHandoff() {
        _ = store.consumePendingVoiceHandoff()
        pendingVoiceHandoff = nil
    }

    func openHost(_ route: String) {
        if let url = URL(string: "\(SharedAppGroup.urlScheme)://\(route)") {
            openHostURL(url)
        }
    }

    func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        isLoading = false
        statusLabel = "Stopped"
    }

    func runOnDraft(preset: AIPresetID, mode: ActionMode) {
        let draft = readDraftText()
        currentDraft = draft
        guard !draft.isEmpty else {
            errorMessage = "Type a draft first, or tap Answer Clipboard to use a copied message."
            return
        }
        startRequest(
            AIAskRequest(
                quotedText: nil,
                draftText: draft,
                preset: preset,
                instruction: nil,
                useWebSearch: (preset == .checkDraft || preset == .factCheck) ? true : useWebSearch
            ),
            mode: mode
        )
    }

    func runOnClipboard(preset: AIPresetID, mode: ActionMode = .insert) {
        let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !clip.isEmpty else {
            errorMessage = "Clipboard is empty. Copy a message in Signal (or any app) first."
            return
        }
        let draft = readDraftText()
        startRequest(
            AIAskRequest(
                quotedText: clip,
                draftText: draft.isEmpty ? nil : draft,
                preset: preset,
                instruction: customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customPrompt,
                useWebSearch: preset == .factCheck ? true : useWebSearch
            ),
            mode: mode
        )
    }

    func runCustomPrompt() {
        let prompt = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = readDraftText()
        let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !prompt.isEmpty || !draft.isEmpty || !(clip ?? "").isEmpty else {
            errorMessage = "Type a prompt or draft first."
            return
        }

        startRequest(
            AIAskRequest(
                quotedText: (clip?.isEmpty == false && draft.isEmpty) ? clip : nil,
                draftText: draft.isEmpty ? nil : draft,
                preset: prompt.isEmpty ? .answerDraft : .custom,
                instruction: prompt.isEmpty ? nil : prompt,
                useWebSearch: useWebSearch
            ),
            mode: .insert
        )
    }

    func appendReviewToDraft() {
        guard !reviewResult.isEmpty, let meta = lastMeta else { return }
        let formatted = PromptBuilder.applyAIPrefix(
            reviewResult,
            provider: meta.provider,
            model: meta.model,
            enabled: includeAILabel
        )
        appendToDraftText(formatted)
        reviewResult = ""
        currentDraft = readDraftText()
    }

    func replaceDraftWithReview() {
        guard !reviewResult.isEmpty, let meta = lastMeta else { return }
        let formatted = PromptBuilder.applyAIPrefix(
            reviewResult,
            provider: meta.provider,
            model: meta.model,
            enabled: includeAILabel
        )
        replaceDraftText(formatted)
        reviewResult = ""
        currentDraft = readDraftText()
    }

    func copyReview() {
        guard !reviewResult.isEmpty else { return }
        UIPasteboard.general.string = reviewResult
    }

    func toggleAttributionOnLastReply() {
        includeAILabel.toggle()
        guard let meta = lastMeta, !lastRawReply.isEmpty, activeMode == .insert else { return }
        let formatted = PromptBuilder.applyAIPrefix(
            lastRawReply,
            provider: meta.provider,
            model: meta.model,
            enabled: includeAILabel
        )
        replaceDraftText(formatted)
        currentDraft = readDraftText()
    }

    private func startRequest(_ request: AIAskRequest, mode: ActionMode) {
        stopStreaming()
        layoutMode = .aiDeck
        activeMode = mode
        errorMessage = nil
        reviewResult = ""
        streamingText = ""
        lastRawReply = ""
        lastMeta = nil
        steps = []
        swimlaneExpanded = true
        isLoading = true
        statusLabel = "Connecting…"

        let cfg = store.loadConfig()
        self.config = cfg
        let apiKey = store.apiKey(for: cfg.provider)

        streamTask = Task {
            do {
                let stream = client.streamAsk(request: request, config: cfg, apiKey: apiKey)
                for try await event in stream {
                    handleStreamEvent(event)
                }
            } catch {
                self.isLoading = false
                self.statusLabel = ""
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func handleStreamEvent(_ event: AIStreamEvent) {
        switch event {
        case .status(let s):
            statusLabel = s

        case .stepStart(let index, let stepType, let label):
            switch stepType {
            case .thought: statusLabel = "Thinking…"
            case .googleSearchCall: statusLabel = "Searching web…"
            case .googleSearchResult: statusLabel = "Reading results…"
            case .urlContextCall: statusLabel = "Reading link…"
            case .modelOutput:
                statusLabel = activeMode == .review ? "Writing fact-check…" : "Writing reply…"
                return
            default:
                break
            }
            if !steps.contains(where: { $0.index == index }) {
                steps.append(SwimlaneStep(index: index, stepType: stepType, label: label))
            }

        case .thoughtDelta(let index, let text):
            if let idx = steps.firstIndex(where: { $0.index == index }) {
                steps[idx].thoughtText += text
            } else {
                var step = SwimlaneStep(index: index, stepType: .thought, label: "Thinking")
                step.thoughtText = text
                steps.append(step)
            }

        case .searchCall(let index, let queries):
            if let first = queries.first {
                statusLabel = "Searching \"\(first)\"…"
            }
            if let idx = steps.firstIndex(where: { $0.index == index }) {
                for q in queries where !steps[idx].queries.contains(q) {
                    steps[idx].queries.append(q)
                }
            }

        case .searchResult(let index, let isError, let sources):
            if let idx = steps.firstIndex(where: { $0.index == index }) {
                steps[idx].status = isError ? .error : .done
                steps[idx].endedAt = Date()
                steps[idx].sources.append(contentsOf: sources)
            }

        case .urlCall(let index, let urls):
            if let idx = steps.firstIndex(where: { $0.index == index }) {
                steps[idx].urls.append(contentsOf: urls)
            }

        case .urlResult(let index, let isError):
            if let idx = steps.firstIndex(where: { $0.index == index }) {
                steps[idx].status = isError ? .error : .done
                steps[idx].endedAt = Date()
            }

        case .textDelta(_, let text):
            statusLabel = activeMode == .review ? "Writing fact-check…" : "Writing reply…"
            streamingText += text

        case .stepStop(let index):
            if let idx = steps.firstIndex(where: { $0.index == index }), steps[idx].status == .running {
                steps[idx].status = .done
                steps[idx].endedAt = Date()
            }

        case .completed(let response):
            isLoading = false
            swimlaneExpanded = false
            streamingText = ""
            lastRawReply = response.reply
            lastMeta = response
            for i in steps.indices where steps[i].status == .running {
                steps[i].status = .done
                steps[i].endedAt = Date()
            }

            switch activeMode {
            case .review:
                statusLabel = "Fact-check ready"
                reviewResult = response.reply
            case .polish:
                statusLabel = "Draft polished"
                replaceDraftText(response.reply)
                currentDraft = readDraftText()
            case .insert:
                statusLabel = "Inserted into reply"
                let formatted = PromptBuilder.applyAIPrefix(
                    response.reply,
                    provider: response.provider,
                    model: response.model,
                    enabled: includeAILabel
                )
                replaceDraftText(formatted)
                currentDraft = readDraftText()
            }
        }
    }
}
