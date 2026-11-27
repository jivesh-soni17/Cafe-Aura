import SwiftUI

struct AuthView: View {
    enum Mode: String, CaseIterable {
        case mobile = "Mobile"
        case customerLogin = "Email"
        case customerRegister = "Sign Up"
        case ownerLogin = "Owner"

        var subtitle: String {
            switch self {
            case .mobile:
                return "Quick sign-in with your phone number"
            case .customerLogin:
                return "Welcome back to Cafe Aura"
            case .customerRegister:
                return "Create your account for faster ordering"
            case .ownerLogin:
                return "Sign in to manage menu & live orders"
            }
        }
    }

    let service: CafeService
    @ObservedObject var authStore: AuthStore
    @ObservedObject var configStore: AppConfigStore
    let allowGuestButton: Bool
    let onAuthenticated: () -> Void

    @State private var mode: Mode = .mobile
    @State private var name = ""
    @State private var emailOrUsername = ""
    @State private var phone = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var appear = false
    @State private var heroDrift = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                heroBanner

                VStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(mode == .customerRegister ? "Join Cafe Aura" : "Sign In")
                            .font(.title3.bold())
                        Text(mode.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Picker("Login Mode", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(4)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    VStack(spacing: 12) {
                        if mode == .mobile {
                            styledField(
                                icon: "phone.fill",
                                placeholder: "Mobile Number (e.g. 9876543210)",
                                text: $phone,
                                keyboard: .phonePad
                            )
                            styledField(
                                icon: "person.fill",
                                placeholder: "Your Name (optional)",
                                text: $name
                            )
                        } else {
                            if mode == .customerRegister {
                                styledField(
                                    icon: "person.fill",
                                    placeholder: "Full Name",
                                    text: $name
                                )
                                styledField(
                                    icon: "phone.fill",
                                    placeholder: "Mobile Number (optional)",
                                    text: $phone,
                                    keyboard: .phonePad
                                )
                            }

                            styledField(
                                icon: mode == .ownerLogin ? "person.badge.key.fill" : "envelope.fill",
                                placeholder: mode == .ownerLogin ? "Owner Username" : "Email Address",
                                text: $emailOrUsername,
                                keyboard: mode == .ownerLogin ? .default : .emailAddress
                            )

                            passwordField
                        }

                        if let err = authStore.errorMessage {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.circle.fill")
                                Text(err)
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(.opacity)
                        }

                        Button {
                            Task { await submit() }
                        } label: {
                            HStack(spacing: 8) {
                                if authStore.isBusy {
                                    ProgressView().tint(.white)
                                } else {
                                    Text(primaryButtonTitle)
                                        .font(.headline)
                                    Image(systemName: "arrow.right")
                                        .font(.subheadline.bold())
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(
                                LinearGradient(
                                    colors: [Color(red: 0.48, green: 0.24, blue: 0.11), Color.orange],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .shadow(color: Color.orange.opacity(0.28), radius: 10, y: 4)
                        }
                        .disabled(authStore.isBusy)
                        .padding(.top, 4)
                    }
                    .animation(.spring(response: 0.35, dampingFraction: 0.82), value: mode)

                    Divider()
                        .padding(.vertical, 2)

                    VStack(spacing: 12) {
                        if allowGuestButton {
                            Button {
                                authStore.continueAsGuest()
                                onAuthenticated()
                            } label: {
                                HStack(spacing: 6) {
                                    Text("Explore Menu as Guest")
                                    Image(systemName: "arrow.right")
                                        .font(.caption.bold())
                                }
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color(.secondarySystemGroupedBackground))
                                .foregroundStyle(Color.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                                )
                            }
                        }

                        firebaseStatusPill
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(Color(.systemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .padding(.top, -22)
                .opacity(appear ? 1 : 0)
                .offset(y: appear ? 0 : 18)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .ignoresSafeArea(edges: .top)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.82)) {
                appear = true
            }
            withAnimation(.easeInOut(duration: 8).repeatForever(autoreverses: true)) {
                heroDrift = true
            }
        }
    }

    private var heroBanner: some View {
        // Color.clear anchors the exact proposed viewport width so the landscape
        // LoginHero image never stretches the parent VStack beyond the screen width.
        Color.clear
            .frame(height: 255)
            .frame(maxWidth: .infinity)
            .overlay {
                Image("LoginHero")
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(heroDrift ? 1.06 : 1.0)
            }
            .clipped()
            .overlay {
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.28),
                        Color.black.opacity(0.45),
                        Color.black.opacity(0.84)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(.yellow)
                        Text("HANDCRAFTED DAILY")
                            .font(.caption2.weight(.heavy))
                            .tracking(1.1)
                    }
                    .foregroundStyle(.white.opacity(0.92))

                    Text(configStore.isLoaded ? configStore.cafeName : "Cafe Aura")
                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Text(configStore.cafeTagline.isEmpty ? "Freshly brewed • Voice AI Barista • Live Tracking" : configStore.cafeTagline)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.86))
                        .lineLimit(2)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 36)
            }
    }

    private var passwordField: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.fill")
                .foregroundStyle(.orange)
                .frame(width: 20)
            Group {
                if showPassword {
                    TextField("Password", text: $password)
                } else {
                    SecureField("Password", text: $password)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()

            Button {
                showPassword.toggle()
            } label: {
                Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var firebaseStatusPill: some View {
        HStack(spacing: 6) {
            Image(systemName: FirebaseManager.shared.isConfigured ? "flame.fill" : "flame")
                .foregroundStyle(FirebaseManager.shared.isConfigured ? .orange : .secondary)
            Text(FirebaseManager.shared.isConfigured ? "Firebase Connected (cafe-aura)" : "Backend Auth Active")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(Capsule())
    }

    private var primaryButtonTitle: String {
        switch mode {
        case .mobile: return "Continue with Mobile"
        case .customerLogin: return "Sign In with Email"
        case .customerRegister: return "Create Account"
        case .ownerLogin: return "Sign In as Owner"
        }
    }

    private func styledField(
        icon: String,
        placeholder: String,
        text: Binding<String>,
        keyboard: UIKeyboardType = .default
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.orange)
                .frame(width: 20)
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(keyboard == .emailAddress || mode == .ownerLogin ? .never : .words)
                .autocorrectionDisabled(keyboard == .emailAddress || mode == .ownerLogin)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func submit() async {
        let ok: Bool
        switch mode {
        case .mobile:
            ok = await authStore.loginWithMobile(phone: phone, name: name, service: service)
        case .customerLogin:
            ok = await authStore.loginCustomer(email: emailOrUsername, password: password, service: service)
        case .customerRegister:
            ok = await authStore.registerCustomer(name: name, email: emailOrUsername, phone: phone, password: password, service: service)
        case .ownerLogin:
            ok = await authStore.loginOwner(username: emailOrUsername, password: password, service: service)
        }
        if ok {
            HapticBridge.success()
            onAuthenticated()
        }
    }
}
