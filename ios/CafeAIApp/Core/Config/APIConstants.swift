import Foundation

enum APIConstants {
    private static let customBaseURLKey = "cafe_custom_api_base_url"

    /// Default points to local Python/SQLite server for Xcode Simulator testing.
    /// Update to "https://yourcafe.com/api/" for production cPanel/VPS PHP hosting.
    static let defaultBaseURL = "http://127.0.0.1:8080/api"

    static var baseURL: String {
        get {
            let stored = UserDefaults.standard.string(forKey: customBaseURLKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let stored, !stored.isEmpty {
                return stored.hasSuffix("/") ? String(stored.dropLast()) : stored
            }
            return defaultBaseURL
        }
        set {
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.isEmpty {
                UserDefaults.standard.removeObject(forKey: customBaseURLKey)
            } else {
                UserDefaults.standard.set(cleaned, forKey: customBaseURLKey)
            }
        }
    }

    static var adminWebURL: URL? {
        if baseURL.hasSuffix("/api") {
            let root = String(baseURL.dropLast(4))
            return URL(string: "\(root)/admin/")
        }
        return URL(string: "\(baseURL)/admin/")
    }

    static func endpoint(_ path: String) -> URL? {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return URL(string: "\(baseURL)/\(trimmed)")
    }

    static func resolveMediaURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return URL(string: trimmed)
        }
        let origin = baseURL.hasSuffix("/api") ? String(baseURL.dropLast(4)) : baseURL
        let path = trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)"
        return URL(string: "\(origin)\(path)")
    }
}
