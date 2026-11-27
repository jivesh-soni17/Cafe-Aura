import Foundation
#if canImport(FirebaseCore)
import FirebaseCore
#endif
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif
#if canImport(FirebaseAnalytics)
import FirebaseAnalytics
#endif

@MainActor
final class FirebaseManager {
    static let shared = FirebaseManager()

    private(set) var isConfigured: Bool = false

    var hasConfigPlist: Bool {
        Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
    }

    func configureIfPossible() {
        #if canImport(FirebaseCore)
        guard hasConfigPlist, FirebaseApp.app() == nil else {
            isConfigured = FirebaseApp.app() != nil
            return
        }
        FirebaseApp.configure()
        isConfigured = true
        #endif
    }

    func logEvent(_ name: String, parameters: [String: Any]? = nil) {
        #if canImport(FirebaseAnalytics)
        guard isConfigured else { return }
        Analytics.logEvent(name, parameters: parameters)
        #endif
    }

    func signIn(email: String, password: String) async throws -> String? {
        #if canImport(FirebaseAuth)
        guard isConfigured else { return nil }
        let result = try await Auth.auth().signIn(withEmail: email, password: password)
        return result.user.uid
        #else
        return nil
        #endif
    }

    func createUser(email: String, password: String) async throws -> String? {
        #if canImport(FirebaseAuth)
        guard isConfigured else { return nil }
        let result = try await Auth.auth().createUser(withEmail: email, password: password)
        return result.user.uid
        #else
        return nil
        #endif
    }

    func signOut() {
        #if canImport(FirebaseAuth)
        guard isConfigured else { return }
        try? Auth.auth().signOut()
        #endif
    }
}
