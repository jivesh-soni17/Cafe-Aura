import Combine
import Foundation

@MainActor
final class CartStore: ObservableObject {
    static let shared = CartStore()

    @Published private(set) var items: [CartItem] = []

    var totalAmount: Double {
        items.reduce(0) { $0 + $1.lineTotal }
    }

    var totalQuantity: Int {
        items.reduce(0) { $0 + $1.quantity }
    }

    func add(_ menuItem: CafeMenuItem, quantity: Int = 1) {
        guard menuItem.isAvailable, quantity > 0 else { return }
        if let idx = items.firstIndex(where: { $0.menuItem.id == menuItem.id }) {
            items[idx].quantity += quantity
        } else {
            items.append(CartItem(menuItem: menuItem, quantity: quantity))
        }
        HapticBridge.lightImpact()
    }

    func addSuggested(_ suggested: [AISuggestedItem]) {
        for item in suggested {
            let menu = CafeMenuItem(
                id: item.menuItemID,
                name: item.name,
                price: item.price,
                category: "AI Pick",
                isAvailable: true
            )
            add(menu, quantity: max(1, item.quantity))
        }
        HapticBridge.success()
    }

    func updateQuantity(for itemID: Int, delta: Int) {
        guard let idx = items.firstIndex(where: { $0.menuItem.id == itemID }) else { return }
        let updated = items[idx].quantity + delta
        if updated <= 0 {
            items.remove(at: idx)
        } else {
            items[idx].quantity = updated
        }
    }

    func remove(itemID: Int) {
        items.removeAll { $0.menuItem.id == itemID }
    }

    func clear() {
        items.removeAll()
    }
}
