import AppIntents
import Foundation
import AICore

struct StartVoiceModeIntent: AppIntent {
    static var title: LocalizedStringResource = "Start SparkKey Voice Mode"
    static var description = IntentDescription(
        "Opens SparkKey directly into real-time Gemini 3.8 Live Voice Mode."
    )
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        if let url = URL(string: "\(SharedAppGroup.urlScheme)://voice") {
            await MainActor.run {
                NotificationCenter.default.post(name: .sparkKeyDeepLink, object: url)
            }
        }
        return .result()
    }
}

struct StartDictateIntent: AppIntent {
    static var title: LocalizedStringResource = "Dictate with SparkKey"
    static var description = IntentDescription(
        "Starts Gemini 3.5 Smart Dictate and prepares the transcript for your keyboard."
    )
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        if let url = URL(string: "\(SharedAppGroup.urlScheme)://dictate") {
            await MainActor.run {
                NotificationCenter.default.post(name: .sparkKeyDeepLink, object: url)
            }
        }
        return .result()
    }
}

struct SparkKeyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartVoiceModeIntent(),
            phrases: [
                "Start voice mode in \(.applicationName)",
                "Talk to \(.applicationName)",
            ],
            shortTitle: "AI Voice Mode",
            systemImageName: "waveform.circle.fill"
        )
        AppShortcut(
            intent: StartDictateIntent(),
            phrases: [
                "Dictate with \(.applicationName)",
            ],
            shortTitle: "Smart Dictate",
            systemImageName: "mic.fill"
        )
    }
}

extension Notification.Name {
    static let sparkKeyDeepLink = Notification.Name("sparkKeyDeepLink")
}
