import SwiftUI
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.tintColor = UIColor(red: 0.48, green: 0.24, blue: 0.11, alpha: 1.0)
        window.overrideUserInterfaceStyle = ThemeStore.shared.appearance.uiStyle
        window.rootViewController = RootShellViewController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

/// Hybrid UIKit Root Controller orchestrating:
/// 1. Animated SplashView overlay while live API config loads
/// 2. AuthView (if user hasn't signed in or selected Guest)
/// 3. MainTabBarController (UIKit TabBar + SwiftUI screens)
final class RootShellViewController: UIViewController {
    private let service = CafeService()
    private lazy var configStore = AppConfigStore(service: service)
    private let authStore = AuthStore.shared
    private let tabBarShell = MainTabBarController()
    private var overlayVC: UIViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        installTabBarShell()
        showSplashThenRoute()
    }

    private func installTabBarShell() {
        addChild(tabBarShell)
        tabBarShell.view.frame = view.bounds
        tabBarShell.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(tabBarShell.view)
        tabBarShell.didMove(toParent: self)
    }

    private func showSplashThenRoute() {
        let splashHost = UIHostingController(rootView: SplashView(configStore: configStore))
        setOverlay(splashHost)

        Task { @MainActor in
            async let loadConfig: () = configStore.load()
            async let minDelay: () = try await Task.sleep(nanoseconds: 2_400_000_000)
            _ = try? await (loadConfig, minDelay)

            if authStore.isLoggedIn || authStore.isGuestMode {
                dismissOverlay()
            } else {
                showAuthOverlay()
            }
        }
    }

    private func showAuthOverlay() {
        let authView = AuthView(
            service: service,
            authStore: authStore,
            configStore: configStore,
            allowGuestButton: true
        ) { [weak self] in
            self?.dismissOverlay()
        }
        let nav = UINavigationController(rootViewController: UIHostingController(rootView: authView))
        nav.setNavigationBarHidden(true, animated: false)
        setOverlay(nav)
    }

    private func setOverlay(_ vc: UIViewController) {
        overlayVC?.willMove(toParent: nil)
        overlayVC?.view.removeFromSuperview()
        overlayVC?.removeFromParent()

        addChild(vc)
        vc.view.frame = view.bounds
        vc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(vc.view)
        vc.didMove(toParent: self)
        overlayVC = vc
    }

    private func dismissOverlay() {
        guard let current = overlayVC else { return }
        UIView.animate(withDuration: 0.4, delay: 0, options: .curveEaseInOut) {
            current.view.alpha = 0
            current.view.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
        } completion: { _ in
            current.willMove(toParent: nil)
            current.view.removeFromSuperview()
            current.removeFromParent()
            self.overlayVC = nil
        }
    }
}
