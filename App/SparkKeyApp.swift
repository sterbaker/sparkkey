import SwiftUI
import AICore

@MainActor
final class AppRouter: ObservableObject {
    enum Tab: String, Hashable {
        case voice
        case dictate
        case settings
        case setup
    }

    @Published var selectedTab: Tab = .voice
    @Published var autoStartVoiceToken: UUID?
    @Published var autoStartDictateToken: UUID?

    func handle(url: URL) {
        guard url.scheme?.lowercased() == SharedAppGroup.urlScheme else { return }
        switch url.host?.lowercased() {
        case "voice":
            selectedTab = .voice
            autoStartVoiceToken = UUID()
        case "dictate":
            selectedTab = .dictate
            autoStartDictateToken = UUID()
        case "settings":
            selectedTab = .settings
        default:
            break
        }
    }
}

@main
struct SparkKeyApp: App {
    @StateObject private var router = AppRouter()
    private let store = SharedConfigStore()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .environmentObject(router)
                .onOpenURL { url in
                    router.handle(url: url)
                }
                .onReceive(NotificationCenter.default.publisher(for: .sparkKeyDeepLink)) { note in
                    if let url = note.object as? URL {
                        router.handle(url: url)
                    }
                }
        }
    }
}
