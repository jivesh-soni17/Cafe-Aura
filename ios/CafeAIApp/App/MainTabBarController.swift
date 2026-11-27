import Combine
import SwiftUI
import UIKit

/// Hybrid UIKit + SwiftUI root container:
/// Uses UIKit UITabBarController & UINavigationController for native tab/nav behavior,
/// while hosting modern SwiftUI feature screens via UIHostingController.
final class MainTabBarController: UITabBarController {
    private let cartStore = CartStore.shared
    private let authStore = AuthStore.shared
    private let themeStore = ThemeStore.shared
    private let service = CafeService()
    private lazy var configStore = AppConfigStore(service: service)
    private var cancellables = Set<AnyCancellable>()
    private var cartNavController: UINavigationController?

    override func viewDidLoad() {
        super.viewDidLoad()
        setupTabs()
        observeCartBadge()
        Task {
            await configStore.load()
        }
    }

    private func setupTabs() {
        let menuVC = makeNav(
            rootView: MenuView(
                service: service,
                cartStore: cartStore,
                configStore: configStore,
                authStore: authStore,
                onOpenCart: { [weak self] in self?.selectedIndex = 2 }
            ),
            title: "Menu",
            systemImage: "cup.and.saucer.fill",
            tag: 0
        )

        let aiVC = makeNav(
            rootView: AIChatView(
                service: service,
                cartStore: cartStore,
                configStore: configStore,
                themeStore: themeStore
            ),
            title: "Voice AI",
            systemImage: "waveform.and.mic",
            tag: 1
        )

        let cartVC = makeNav(
            rootView: CartView(
                service: service,
                cartStore: cartStore,
                configStore: configStore,
                authStore: authStore
            ) { [weak self] in
                self?.selectedIndex = 3
            },
            title: "Cart",
            systemImage: "bag.fill",
            tag: 2
        )
        self.cartNavController = cartVC

        let ordersVC = makeNav(
            rootView: OrdersView(service: service, cartStore: cartStore, configStore: configStore) { [weak self] in
                self?.selectedIndex = 2
            },
            title: "Orders",
            systemImage: "bicycle",
            tag: 3
        )

        let settingsVC = makeNav(
            rootView: OwnerPanelView(
                service: service,
                configStore: configStore,
                authStore: authStore,
                themeStore: themeStore
            ),
            title: "Settings",
            systemImage: "gearshape.fill",
            tag: 4
        )

        viewControllers = [menuVC, aiVC, cartVC, ordersVC, settingsVC]
    }

    private func makeNav<Content: View>(
        rootView: Content,
        title: String,
        systemImage: String,
        tag: Int
    ) -> UINavigationController {
        let host = UIHostingController(rootView: rootView)
        host.navigationItem.title = title
        let nav = UINavigationController(rootViewController: host)
        nav.navigationBar.prefersLargeTitles = true
        nav.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: systemImage), tag: tag)
        return nav
    }

    private func observeCartBadge() {
        cartStore.$items
            .receive(on: DispatchQueue.main)
            .sink { [weak self] items in
                let count = items.reduce(0) { $0 + $1.quantity }
                self?.cartNavController?.tabBarItem.badgeValue = count > 0 ? "\(count)" : nil
            }
            .store(in: &cancellables)
    }
}
