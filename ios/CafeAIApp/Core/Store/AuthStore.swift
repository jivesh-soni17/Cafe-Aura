import Foundation

struct AuthSessionRecord: Codable, Sendable {
    let userID: Int
    let name: String
    let emailOrUsername: String
    let phone: String
    let role: String
    let token: String
    let firebaseUID: String
}

@MainActor
final class AuthStore: ObservableObject {
    static let shared = AuthStore()

    private let keychainAccount = "cafe_auth_session"
    private let guestFlagKey = "cafe_guest_mode"

    @Published private(set) var session: AuthSessionRecord?
    @Published var isGuestMode: Bool = false
    @Published var isBusy: Bool = false
    @Published var errorMessage: String?

    var isLoggedIn: Bool { session != nil }
    var isOwner: Bool { session?.role == "owner" }
    var ownerToken: String? { isOwner ? session?.token : nil }
    var displayName: String { session?.name ?? (isGuestMode ? "Guest" : "Sign In") }

    private init() {
        if let data = KeychainHelper.load(account: keychainAccount),
           let decoded = try? JSONDecoder().decode(AuthSessionRecord.self, from: data) {
            session = decoded
        }
        isGuestMode = UserDefaults.standard.bool(forKey: guestFlagKey)
    }

    func continueAsGuest() {
        isGuestMode = true
        UserDefaults.standard.set(true, forKey: guestFlagKey)
        FirebaseManager.shared.logEvent("continue_as_guest")
    }

    func loginCustomer(email: String, password: String, service: CafeService) async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            if let fbUID = try? await FirebaseManager.shared.signIn(email: email, password: password) {
                let synced = try await service.customerFirebaseSync(email: email, name: "", phone: "", firebaseUID: fbUID)
                saveSession(synced)
                FirebaseManager.shared.logEvent("login", parameters: ["method": "firebase"])
                return true
            }
            let user = try await service.customerLogin(email: email, password: password)
            saveSession(user)
            FirebaseManager.shared.logEvent("login", parameters: ["method": "email"])
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func loginWithMobile(phone: String, name: String, service: CafeService) async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let user = try await service.customerPhoneLogin(phone: phone, name: name)
            saveSession(user)
            FirebaseManager.shared.logEvent("login", parameters: ["method": "mobile"])
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func registerCustomer(name: String, email: String, phone: String, password: String, service: CafeService) async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let fbUID = (try? await FirebaseManager.shared.createUser(email: email, password: password)) ?? ""
            let user = try await service.customerRegister(
                name: name,
                email: email,
                phone: phone,
                password: password,
                firebaseUID: fbUID
            )
            saveSession(user)
            FirebaseManager.shared.logEvent("sign_up", parameters: ["method": fbUID.isEmpty ? "email" : "firebase"])
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func loginOwner(username: String, password: String, service: CafeService) async -> Bool {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let admin = try await service.adminLogin(username: username, password: password)
            let record = AuthSessionRecord(
                userID: 0,
                name: admin.username,
                emailOrUsername: admin.username,
                phone: "",
                role: admin.role,
                token: admin.token,
                firebaseUID: ""
            )
            saveSession(record)
            FirebaseManager.shared.logEvent("owner_login")
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func logout() {
        session = nil
        isGuestMode = false
        KeychainHelper.delete(account: keychainAccount)
        UserDefaults.standard.set(false, forKey: guestFlagKey)
        FirebaseManager.shared.signOut()
    }

    private func saveSession(_ customer: CustomerUser) {
        let record = AuthSessionRecord(
            userID: customer.id,
            name: customer.name,
            emailOrUsername: customer.email,
            phone: customer.phone,
            role: customer.role,
            token: customer.token,
            firebaseUID: customer.firebaseUID
        )
        saveSession(record)
    }

    private func saveSession(_ record: AuthSessionRecord) {
        session = record
        isGuestMode = false
        UserDefaults.standard.set(false, forKey: guestFlagKey)
        if let encoded = try? JSONEncoder().encode(record) {
            KeychainHelper.save(encoded, account: keychainAccount)
        }
    }
}
