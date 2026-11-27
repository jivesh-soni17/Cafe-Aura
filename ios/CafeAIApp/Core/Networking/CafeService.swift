import Foundation

final class CafeService: @unchecked Sendable {
    private let client: APIClient

    init(client: APIClient = APIClient()) {
        self.client = client
    }

    func fetchAppConfig() async throws -> AppConfigData {
        try await client.get("app_config.php")
    }

    func fetchMenu(includeUnavailable: Bool = false) async throws -> [CafeMenuItem] {
        let query = includeUnavailable ? "menu_list.php?include_unavailable=1" : "menu_list.php"
        return try await client.get(query)
    }

    func fetchOrders() async throws -> [CafeOrder] {
        try await client.get("order_list.php")
    }

    func fetchOrderDetail(id: Int) async throws -> CafeOrder {
        try await client.get("order_detail.php?id=\(id)")
    }

    func placeOrder(
        customerName: String,
        customerPhone: String,
        deliveryAddress: String,
        deliveryLat: Double? = nil,
        deliveryLng: Double? = nil,
        notes: String,
        items: [CartItem]
    ) async throws -> CafeOrder {
        struct OrderItemPayload: Encodable {
            let menu_item_id: Int
            let quantity: Int
        }
        struct PlaceOrderPayload: Encodable {
            let customer_name: String
            let customer_phone: String
            let delivery_address: String
            let delivery_lat: Double?
            let delivery_lng: Double?
            let notes: String
            let items: [OrderItemPayload]
        }

        let payload = PlaceOrderPayload(
            customer_name: customerName,
            customer_phone: customerPhone,
            delivery_address: deliveryAddress,
            delivery_lat: deliveryLat,
            delivery_lng: deliveryLng,
            notes: notes,
            items: items.map { OrderItemPayload(menu_item_id: $0.menuItem.id, quantity: $0.quantity) }
        )
        return try await client.post("place_order.php", body: payload)
    }

    func createPaymentSession(orderID: Int) async throws -> PaymentSessionData {
        struct PayPayload: Encodable {
            let order_id: Int
        }
        return try await client.post("create_payment.php", body: PayPayload(order_id: orderID))
    }

    func askAI(message: String, mode: String = "customer", token: String? = nil) async throws -> AIChatResponseData {
        struct ChatPayload: Encodable {
            let message: String
            let mode: String
        }
        return try await client.post("ai_chat.php", body: ChatPayload(message: message, mode: mode), token: token)
    }

    func adminLogin(username: String, password: String) async throws -> AdminSession {
        struct LoginPayload: Encodable {
            let username: String
            let password: String
        }
        return try await client.post("login.php", body: LoginPayload(username: username, password: password))
    }

    func customerLogin(email: String, password: String) async throws -> CustomerUser {
        struct Payload: Encodable {
            let action: String
            let email: String
            let password: String
        }
        return try await client.post("customer_auth.php", body: Payload(action: "login", email: email, password: password))
    }

    func customerRegister(name: String, email: String, phone: String, password: String, firebaseUID: String) async throws -> CustomerUser {
        struct Payload: Encodable {
            let action: String
            let name: String
            let email: String
            let phone: String
            let password: String
            let firebase_uid: String
        }
        return try await client.post(
            "customer_auth.php",
            body: Payload(action: "register", name: name, email: email, phone: phone, password: password, firebase_uid: firebaseUID)
        )
    }

    func customerFirebaseSync(email: String, name: String, phone: String, firebaseUID: String) async throws -> CustomerUser {
        struct Payload: Encodable {
            let action: String
            let email: String
            let name: String
            let phone: String
            let firebase_uid: String
        }
        return try await client.post(
            "customer_auth.php",
            body: Payload(action: "firebase_sync", email: email, name: name, phone: phone, firebase_uid: firebaseUID)
        )
    }

    func customerPhoneLogin(phone: String, name: String, firebaseUID: String = "") async throws -> CustomerUser {
        struct Payload: Encodable {
            let action: String
            let phone: String
            let name: String
            let firebase_uid: String
        }
        return try await client.post(
            "customer_auth.php",
            body: Payload(action: "phone_login", phone: phone, name: name, firebase_uid: firebaseUID)
        )
    }

    func rateOrder(orderID: Int, rating: Int, review: String) async throws -> CafeOrder {
        struct Payload: Encodable {
            let order_id: Int
            let rating: Int
            let review: String
        }
        return try await client.post("rate_order.php", body: Payload(order_id: orderID, rating: rating, review: review))
    }

    func cancelOrder(orderID: Int, reason: String) async throws -> CafeOrder {
        struct Payload: Encodable {
            let order_id: Int
            let reason: String
        }
        return try await client.post("cancel_order.php", body: Payload(order_id: orderID, reason: reason))
    }

    func updateCafeSettings(cafeName: String, tagline: String, currency: String, token: String) async throws {
        struct Payload: Encodable {
            let cafe_name: String
            let cafe_tagline: String
            let currency_symbol: String
        }
        struct EmptyData: Decodable {}
        let _: EmptyData? = try? await client.post(
            "settings_update.php",
            body: Payload(cafe_name: cafeName, cafe_tagline: tagline, currency_symbol: currency),
            token: token
        )
    }

    func addCategory(name: String, iconName: String = "cup.and.saucer.fill", token: String) async throws -> CafeCategory {
        struct CategoryPayload: Encodable {
            let name: String
            let icon_name: String
        }
        return try await client.post("category_add.php", body: CategoryPayload(name: name, icon_name: iconName), token: token)
    }

    func addMenuItem(
        name: String,
        price: Double,
        category: String,
        description: String,
        token: String
    ) async throws -> CafeMenuItem {
        struct AddPayload: Encodable {
            let name: String
            let price: Double
            let category: String
            let description: String
            let is_available: Bool
        }
        return try await client.post(
            "menu_add.php",
            body: AddPayload(name: name, price: price, category: category, description: description, is_available: true),
            token: token
        )
    }

    func updateMenuItem(
        id: Int,
        name: String? = nil,
        price: Double? = nil,
        isAvailable: Bool? = nil,
        token: String
    ) async throws -> CafeMenuItem {
        struct UpdatePayload: Encodable {
            let id: Int
            let name: String?
            let price: Double?
            let is_available: Bool?
        }
        return try await client.post(
            "menu_update.php",
            body: UpdatePayload(id: id, name: name, price: price, is_available: isAvailable),
            token: token
        )
    }

    func updateOrderStatus(orderID: Int, status: String, token: String) async throws -> CafeOrder {
        struct StatusPayload: Encodable {
            let id: Int
            let status: String
        }
        return try await client.post("order_status.php", body: StatusPayload(id: orderID, status: status), token: token)
    }
}
