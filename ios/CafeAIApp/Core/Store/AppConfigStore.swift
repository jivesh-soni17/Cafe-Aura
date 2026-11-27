import Foundation

@MainActor
final class AppConfigStore: ObservableObject {
    @Published private(set) var config: AppConfigData?
    @Published private(set) var isLoaded: Bool = false

    private let service: CafeService

    init(service: CafeService = CafeService()) {
        self.service = service
    }

    var cafeName: String { config?.cafeName ?? "Cafe Aura" }
    var cafeTagline: String { config?.cafeTagline ?? "" }
    var currencySymbol: String { config?.currencySymbol ?? "" }
    var categories: [CafeCategory] { config?.categories ?? [] }
    var banners: [PromoBanner] { config?.banners ?? [] }
    var orderStatuses: [String] { config?.orderStatuses ?? [] }
    var customerAIPrompts: [AIPromptItem] { config?.customerAIPrompts ?? [] }
    var customerAIWelcome: String { config?.customerAIWelcome ?? "" }

    func iconName(for categoryName: String) -> String {
        categories.first(where: { $0.name.caseInsensitiveCompare(categoryName) == .orderedSame })?.iconName
            ?? "cup.and.saucer.fill"
    }

    func formatPrice(_ amount: Double) -> String {
        "\(currencySymbol)\(Int(amount))"
    }

    func load() async {
        do {
            config = try await service.fetchAppConfig()
            isLoaded = true
        } catch {
            // Keep nil so views show live retry state
        }
    }
}
