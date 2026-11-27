import SwiftUI
import UIKit

enum AppAppearance: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var uiStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@MainActor
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()

    private let appearanceKey = "cafe_app_appearance"
    private let autoSpeakKey = "cafe_voice_auto_speak"
    private let voiceLocaleKey = "cafe_voice_locale"

    @Published var appearance: AppAppearance {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: appearanceKey)
            applyAppearance()
        }
    }

    @Published var autoSpeakReplies: Bool {
        didSet {
            UserDefaults.standard.set(autoSpeakReplies, forKey: autoSpeakKey)
        }
    }

    @Published var voiceLocale: String {
        didSet {
            UserDefaults.standard.set(voiceLocale, forKey: voiceLocaleKey)
        }
    }

    private init() {
        let saved = UserDefaults.standard.string(forKey: appearanceKey) ?? AppAppearance.system.rawValue
        appearance = AppAppearance(rawValue: saved) ?? .system
        if UserDefaults.standard.object(forKey: autoSpeakKey) == nil {
            autoSpeakReplies = true
        } else {
            autoSpeakReplies = UserDefaults.standard.bool(forKey: autoSpeakKey)
        }
        voiceLocale = UserDefaults.standard.string(forKey: voiceLocaleKey) ?? "en-IN"
        applyAppearance()
    }

    func applyAppearance() {
        let style = appearance.uiStyle
        for scene in UIApplication.shared.connectedScenes {
            if let windowScene = scene as? UIWindowScene {
                for window in windowScene.windows {
                    UIView.transition(with: window, duration: 0.25, options: .transitionCrossDissolve) {
                        window.overrideUserInterfaceStyle = style
                    }
                }
            }
        }
    }
}
