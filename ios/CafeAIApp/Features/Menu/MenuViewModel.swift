import Foundation

@MainActor
final class MenuViewModel: ObservableObject {
    @Published var items: [CafeMenuItem] = []
    @Published var selectedCategory: String = "All"
    @Published var searchText: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    private let service: CafeService

    init(service: CafeService) {
        self.service = service
    }

    func categories(from configCategories: [CafeCategory]) -> [String] {
        var ordered = configCategories.map(\.name)
        for item in items where !ordered.contains(item.category) && !item.category.isEmpty {
            ordered.append(item.category)
        }
        return ["All"] + ordered
    }

    var filteredItems: [CafeMenuItem] {
        items.filter { item in
            guard item.isAvailable else { return false }
            let matchesCategory = selectedCategory == "All" || item.category == selectedCategory
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchesSearch = query.isEmpty
                || item.name.lowercased().contains(query)
                || item.description.lowercased().contains(query)
            return matchesCategory && matchesSearch
        }
    }

    func loadMenu() async {
        isLoading = true
        errorMessage = nil
        do {
            items = try await service.fetchMenu(includeUnavailable: false)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
