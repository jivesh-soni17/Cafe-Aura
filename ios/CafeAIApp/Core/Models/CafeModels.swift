import Foundation

struct APIEnvelope<T: Decodable>: Decodable {
    let status: Bool
    let message: String
    let data: T?
}

struct CafeCategory: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let iconName: String
    let sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case id, name
        case iconName = "icon_name"
        case sortOrder = "sort_order"
    }
}

struct PromoBanner: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let subtitle: String
    let badgeText: String
    let accentHex: String
    let filterCategory: String

    enum CodingKeys: String, CodingKey {
        case id, title, subtitle
        case badgeText = "badge_text"
        case accentHex = "accent_hex"
        case filterCategory = "filter_category"
    }
}

struct AIPromptItem: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let label: String
    let prompt: String
}

struct AppConfigData: Codable, Sendable {
    let cafeName: String
    let cafeTagline: String
    let currencySymbol: String
    let customerAIWelcome: String
    let categories: [CafeCategory]
    let banners: [PromoBanner]
    let orderStatuses: [String]
    let customerAIPrompts: [AIPromptItem]
    let adminAIPrompts: [AIPromptItem]

    enum CodingKeys: String, CodingKey {
        case cafeName = "cafe_name"
        case cafeTagline = "cafe_tagline"
        case currencySymbol = "currency_symbol"
        case customerAIWelcome = "customer_ai_welcome"
        case categories, banners
        case orderStatuses = "order_statuses"
        case customerAIPrompts = "customer_ai_prompts"
        case adminAIPrompts = "admin_ai_prompts"
    }
}

struct CafeMenuItem: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let price: Double
    let originalPrice: Double?
    let category: String
    let description: String
    let imageURL: String
    let isVeg: Bool
    let rating: Double
    let prepTimeMins: Int
    let tag: String
    let isAvailable: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, price, category, description, rating, tag
        case originalPrice = "original_price"
        case imageURL = "image_url"
        case isVeg = "is_veg"
        case prepTimeMins = "prep_time_mins"
        case isAvailable = "is_available"
    }

    init(
        id: Int,
        name: String,
        price: Double,
        originalPrice: Double? = nil,
        category: String,
        description: String = "",
        imageURL: String = "",
        isVeg: Bool = true,
        rating: Double = 4.7,
        prepTimeMins: Int = 10,
        tag: String = "",
        isAvailable: Bool = true
    ) {
        self.id = id
        self.name = name
        self.price = price
        self.originalPrice = originalPrice
        self.category = category
        self.description = description
        self.imageURL = imageURL
        self.isVeg = isVeg
        self.rating = rating
        self.prepTimeMins = prepTimeMins
        self.tag = tag
        self.isAvailable = isAvailable
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        price = try container.decode(Double.self, forKey: .price)
        originalPrice = try container.decodeIfPresent(Double.self, forKey: .originalPrice)
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? ""
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        imageURL = try container.decodeIfPresent(String.self, forKey: .imageURL) ?? ""
        rating = try container.decodeIfPresent(Double.self, forKey: .rating) ?? 4.6
        prepTimeMins = try container.decodeIfPresent(Int.self, forKey: .prepTimeMins) ?? 10
        tag = try container.decodeIfPresent(String.self, forKey: .tag) ?? ""
        if let boolVeg = try? container.decode(Bool.self, forKey: .isVeg) {
            isVeg = boolVeg
        } else if let intVeg = try? container.decode(Int.self, forKey: .isVeg) {
            isVeg = intVeg == 1
        } else {
            isVeg = true
        }
        if let boolValue = try? container.decode(Bool.self, forKey: .isAvailable) {
            isAvailable = boolValue
        } else if let intValue = try? container.decode(Int.self, forKey: .isAvailable) {
            isAvailable = intValue == 1
        } else {
            isAvailable = true
        }
    }

    var discountPercent: Int? {
        guard let originalPrice, originalPrice > price else { return nil }
        return Int(((originalPrice - price) / originalPrice) * 100)
    }
}

struct CartItem: Identifiable, Hashable, Sendable {
    var id: Int { menuItem.id }
    let menuItem: CafeMenuItem
    var quantity: Int

    var lineTotal: Double {
        menuItem.price * Double(quantity)
    }
}

struct OrderLineItem: Codable, Hashable, Sendable {
    let menuItemID: Int
    let name: String
    let quantity: Int
    let unitPrice: Double
    let lineTotal: Double

    enum CodingKeys: String, CodingKey {
        case menuItemID = "menu_item_id"
        case name, quantity
        case unitPrice = "unit_price"
        case lineTotal = "line_total"
    }
}

struct CafeOrder: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let customerName: String
    let customerPhone: String
    let deliveryAddress: String
    let cafeLat: Double
    let cafeLng: Double
    let deliveryLat: Double
    let deliveryLng: Double
    let riderLat: Double
    let riderLng: Double
    let riderName: String
    let riderPhone: String
    let totalAmount: Double
    let status: String
    let paymentStatus: String
    let paymentMethod: String
    let paymentTxnID: String
    let etaMinutes: Int
    let customerRating: Int?
    let customerReview: String
    let cancelReason: String
    let notes: String
    let createdAt: String
    let updatedAt: String
    let items: [OrderLineItem]

    enum CodingKeys: String, CodingKey {
        case id, status, notes, items
        case customerName = "customer_name"
        case customerPhone = "customer_phone"
        case deliveryAddress = "delivery_address"
        case cafeLat = "cafe_lat"
        case cafeLng = "cafe_lng"
        case deliveryLat = "delivery_lat"
        case deliveryLng = "delivery_lng"
        case riderLat = "rider_lat"
        case riderLng = "rider_lng"
        case riderName = "rider_name"
        case riderPhone = "rider_phone"
        case totalAmount = "total_amount"
        case paymentStatus = "payment_status"
        case paymentMethod = "payment_method"
        case paymentTxnID = "payment_txn_id"
        case etaMinutes = "eta_minutes"
        case customerRating = "customer_rating"
        case customerReview = "customer_review"
        case cancelReason = "cancel_reason"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        customerName = try container.decodeIfPresent(String.self, forKey: .customerName) ?? "Guest"
        customerPhone = try container.decodeIfPresent(String.self, forKey: .customerPhone) ?? ""
        deliveryAddress = try container.decodeIfPresent(String.self, forKey: .deliveryAddress) ?? "Counter Pickup"
        cafeLat = try container.decodeIfPresent(Double.self, forKey: .cafeLat) ?? 28.6315
        cafeLng = try container.decodeIfPresent(Double.self, forKey: .cafeLng) ?? 77.2167
        deliveryLat = try container.decodeIfPresent(Double.self, forKey: .deliveryLat) ?? (cafeLat + 0.0085)
        deliveryLng = try container.decodeIfPresent(Double.self, forKey: .deliveryLng) ?? (cafeLng + 0.0072)
        riderLat = try container.decodeIfPresent(Double.self, forKey: .riderLat) ?? cafeLat
        riderLng = try container.decodeIfPresent(Double.self, forKey: .riderLng) ?? cafeLng
        riderName = try container.decodeIfPresent(String.self, forKey: .riderName) ?? "Cafe Aura Rider"
        riderPhone = try container.decodeIfPresent(String.self, forKey: .riderPhone) ?? ""
        totalAmount = try container.decodeIfPresent(Double.self, forKey: .totalAmount) ?? 0.0
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "Pending"
        paymentStatus = try container.decodeIfPresent(String.self, forKey: .paymentStatus) ?? "Pending"
        paymentMethod = try container.decodeIfPresent(String.self, forKey: .paymentMethod) ?? ""
        paymentTxnID = try container.decodeIfPresent(String.self, forKey: .paymentTxnID) ?? ""
        etaMinutes = try container.decodeIfPresent(Int.self, forKey: .etaMinutes) ?? 15
        customerRating = try container.decodeIfPresent(Int.self, forKey: .customerRating)
        customerReview = try container.decodeIfPresent(String.self, forKey: .customerReview) ?? ""
        cancelReason = try container.decodeIfPresent(String.self, forKey: .cancelReason) ?? ""
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt) ?? createdAt
        items = try container.decodeIfPresent([OrderLineItem].self, forKey: .items) ?? []
    }
}

struct PaymentSessionData: Codable, Identifiable, Sendable {
    var id: String { txnRef }
    let orderID: Int
    let txnRef: String
    let amount: Double
    let checkoutURL: String

    enum CodingKeys: String, CodingKey {
        case orderID = "order_id"
        case txnRef = "txn_ref"
        case amount
        case checkoutURL = "checkout_url"
    }
}

struct AdminSession: Codable, Sendable {
    let token: String
    let username: String
    let role: String
}

struct CustomerUser: Codable, Sendable {
    let id: Int
    let name: String
    let email: String
    let phone: String
    let token: String
    let role: String
    let firebaseUID: String

    enum CodingKeys: String, CodingKey {
        case id, name, email, phone, token, role
        case firebaseUID = "firebase_uid"
    }
}

struct AISuggestedItem: Codable, Identifiable, Hashable, Sendable {
    var id: Int { menuItemID }
    let menuItemID: Int
    let name: String
    let price: Double
    let quantity: Int

    enum CodingKeys: String, CodingKey {
        case menuItemID = "menu_item_id"
        case name, price, quantity
    }
}

struct AIChatResponseData: Codable, Sendable {
    let reply: String
    let suggestedItems: [AISuggestedItem]
    let provider: String

    enum CodingKeys: String, CodingKey {
        case reply, provider
        case suggestedItems = "suggested_items"
    }
}

struct ChatMessage: Identifiable, Hashable, Sendable {
    let id = UUID()
    let isUser: Bool
    let text: String
    let suggestedItems: [AISuggestedItem]
    let timestamp = Date()
}
