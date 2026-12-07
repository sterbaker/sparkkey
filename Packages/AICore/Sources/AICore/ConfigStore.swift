import Foundation
import Security

public enum SharedAppGroup {
    /// Update this identifier to match your Apple Developer Team App Group in Signing & Capabilities.
    public static let suiteName = "group.com.sparkkey.aikeyboard"
    public static let keychainService = "com.sparkkey.aikeyboard.secrets"
    public static let urlScheme = "sparkkey"

    public static let configDefaultsKey = "sparkkey.ai.config.v1"
    public static let pendingHandoffTextKey = "sparkkey.voice.handoff.text"
    public static let pendingHandoffTimestampKey = "sparkkey.voice.handoff.ts"
}

public protocol SecretStore: Sendable {
    func saveKey(_ value: String, for provider: AIProviderID) throws
    func loadKey(for provider: AIProviderID) -> String?
    func deleteKey(for provider: AIProviderID)
}

public final class KeychainSecretStore: SecretStore, @unchecked Sendable {
    private let service: String
    private let accessGroup: String?

    public init(service: String = SharedAppGroup.keychainService, accessGroup: String? = nil) {
        self.service = service
        self.accessGroup = accessGroup
    }

    public func saveKey(_ value: String, for provider: AIProviderID) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            deleteKey(for: provider)
            return
        }

        deleteKey(for: provider)

        var query = baseQuery(for: provider)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: "Keychain save failed (OSStatus \(status))."]
            )
        }
    }

    public func loadKey(for provider: AIProviderID) -> String? {
        var query = baseQuery(for: provider)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func deleteKey(for provider: AIProviderID) {
        let query = baseQuery(for: provider)
        SecItemDelete(query as CFDictionary)
    }

    private func baseQuery(for provider: AIProviderID) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "api_key_\(provider.rawValue)",
        ]
        if let accessGroup, !accessGroup.isEmpty {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }
}

public final class SharedConfigStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let secrets: SecretStore

    public init(
        suiteName: String = SharedAppGroup.suiteName,
        secrets: SecretStore = KeychainSecretStore()
    ) {
        self.defaults = UserDefaults(suiteName: suiteName) ?? .standard
        self.secrets = secrets
    }

    public func loadConfig() -> AIConfig {
        guard let data = defaults.data(forKey: SharedAppGroup.configDefaultsKey),
              let decoded = try? JSONDecoder().decode(AIConfig.self, from: data) else {
            return .default
        }
        return decoded
    }

    public func saveConfig(_ config: AIConfig) {
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: SharedAppGroup.configDefaultsKey)
        }
    }

    public func saveAPIKey(_ key: String, for provider: AIProviderID) throws {
        try secrets.saveKey(key, for: provider)
    }

    public func apiKey(for provider: AIProviderID) -> String? {
        if let saved = secrets.loadKey(for: provider), !saved.isEmpty {
            return saved
        }
        let env = ProcessInfo.processInfo.environment
        switch provider {
        case .gemini:
            return env["GEMINI_API_KEY"] ?? env["GOOGLE_API_KEY"]
        case .venice:
            return env["VENICE_API_KEY"]
        case .custom:
            return env["CUSTOM_AI_API_KEY"]
        }
    }

    public func hasAPIKey(for provider: AIProviderID) -> Bool {
        apiKey(for: provider) != nil
    }

    public func clearAPIKey(for provider: AIProviderID) {
        secrets.deleteKey(for: provider)
    }

    // MARK: - Voice / Dictate Handoff (Host App -> Keyboard Extension)

    public func setPendingVoiceHandoff(_ text: String) {
        defaults.set(text, forKey: SharedAppGroup.pendingHandoffTextKey)
        defaults.set(Date().timeIntervalSince1970, forKey: SharedAppGroup.pendingHandoffTimestampKey)
    }

    public func consumePendingVoiceHandoff(maxAgeSeconds: TimeInterval = 300) -> String? {
        guard let text = defaults.string(forKey: SharedAppGroup.pendingHandoffTextKey),
              !text.isEmpty else {
            return nil
        }
        let ts = defaults.double(forKey: SharedAppGroup.pendingHandoffTimestampKey)
        defaults.removeObject(forKey: SharedAppGroup.pendingHandoffTextKey)
        defaults.removeObject(forKey: SharedAppGroup.pendingHandoffTimestampKey)

        if ts > 0, Date().timeIntervalSince1970 - ts > maxAgeSeconds {
            return nil
        }
        return text
    }

    public func peekPendingVoiceHandoff(maxAgeSeconds: TimeInterval = 300) -> String? {
        guard let text = defaults.string(forKey: SharedAppGroup.pendingHandoffTextKey),
              !text.isEmpty else {
            return nil
        }
        let ts = defaults.double(forKey: SharedAppGroup.pendingHandoffTimestampKey)
        if ts > 0, Date().timeIntervalSince1970 - ts > maxAgeSeconds {
            return nil
        }
        return text
    }
}
