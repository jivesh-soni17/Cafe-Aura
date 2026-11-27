import Foundation

@MainActor
final class OrdersViewModel: ObservableObject {
    @Published var orders: [CafeOrder] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let service: CafeService

    init(service: CafeService) {
        self.service = service
    }

    func loadOrders() async {
        isLoading = true
        errorMessage = nil
        do {
            orders = try await service.fetchOrders()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
