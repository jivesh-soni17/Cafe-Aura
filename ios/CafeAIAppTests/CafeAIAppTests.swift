import XCTest
@testable import CafeAIApp

final class CafeAIAppTests: XCTestCase {
    func testAppConfigDecoding() throws {
        let json = """
        {
          "status": true,
          "message": "App configuration fetched",
          "data": {
            "cafe_name": "Cafe Aura",
            "cafe_tagline": "Freshly brewed in 10 mins",
            "currency_symbol": "₹",
            "customer_ai_welcome": "Welcome!",
            "categories": [
              { "id": 1, "name": "Coffee", "icon_name": "cup.and.saucer.fill", "sort_order": 1 }
            ],
            "banners": [
              { "id": 1, "title": "Flash Deal", "subtitle": "20% OFF", "badge_text": "DEAL", "accent_hex": "#7A3E1D", "filter_category": "Coffee" }
            ],
            "order_statuses": ["Pending", "Confirmed", "Preparing", "Out for Delivery", "Completed", "Cancelled"],
            "customer_ai_prompts": [
              { "id": 1, "label": "Combo", "prompt": "Suggest combo under 300" }
            ],
            "admin_ai_prompts": []
          }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(APIEnvelope<AppConfigData>.self, from: json)
        XCTAssertTrue(decoded.status)
        XCTAssertEqual(decoded.data?.cafeName, "Cafe Aura")
        XCTAssertEqual(decoded.data?.banners.count, 1)
        XCTAssertEqual(decoded.data?.categories.first?.name, "Coffee")
        XCTAssertEqual(decoded.data?.orderStatuses.count, 6)
    }

    func testMenuResponseDecodingWithDiscountAndRatings() throws {
        let json = """
        {
          "status": true,
          "message": "Menu fetched successfully",
          "data": [
            { "id": 1, "name": "Cappuccino", "price": 150, "original_price": 200, "category": "Coffee", "is_veg": 1, "rating": 4.9, "prep_time_mins": 6, "tag": "Bestseller", "is_available": true },
            { "id": 2, "name": "Cold Coffee", "price": 180, "category": "Cold Brews", "is_available": 0 }
          ]
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(APIEnvelope<[CafeMenuItem]>.self, from: json)
        XCTAssertTrue(decoded.status)
        XCTAssertEqual(decoded.data?.count, 2)
        XCTAssertEqual(decoded.data?[0].discountPercent, 25)
        XCTAssertEqual(decoded.data?[0].rating, 4.9)
        XCTAssertEqual(decoded.data?[1].isAvailable, false)
    }

    func testOrderDecodingWithPaymentAndTrackingFields() throws {
        let json = """
        {
          "status": true,
          "message": "Order detail fetched",
          "data": {
            "id": 12,
            "customer_name": "Riya",
            "customer_phone": "9999999999",
            "delivery_address": "Table 4",
            "cafe_lat": 28.6315,
            "cafe_lng": 77.2167,
            "delivery_lat": 28.6400,
            "delivery_lng": 77.2239,
            "rider_lat": 28.6350,
            "rider_lng": 77.2200,
            "rider_name": "Rohan",
            "rider_phone": "+919876500112",
            "total_amount": 300,
            "status": "Out for Delivery",
            "payment_status": "Paid",
            "payment_method": "UPI",
            "payment_txn_id": "GW_ABC123",
            "eta_minutes": 4,
            "notes": "",
            "created_at": "2026-11-26 16:00:00",
            "updated_at": "2026-11-26 16:05:00",
            "items": []
          }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(APIEnvelope<CafeOrder>.self, from: json)
        XCTAssertEqual(decoded.data?.paymentStatus, "Paid")
        XCTAssertEqual(decoded.data?.paymentMethod, "UPI")
        XCTAssertEqual(decoded.data?.etaMinutes, 4)
        XCTAssertEqual(decoded.data?.riderName, "Rohan")
    }

    func testCustomerUserDecodingWithFirebaseUID() throws {
        let json = """
        {
          "status": true,
          "message": "Firebase account synced",
          "data": {
            "id": 3,
            "name": "Aarav",
            "email": "aarav@cafe.test",
            "phone": "9876543210",
            "token": "tok_123",
            "role": "customer",
            "firebase_uid": "fb_uid_abc"
          }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(APIEnvelope<CustomerUser>.self, from: json)
        XCTAssertEqual(decoded.data?.name, "Aarav")
        XCTAssertEqual(decoded.data?.firebaseUID, "fb_uid_abc")
    }

    @MainActor
    func testCartStoreTotalsAndQuantities() {
        let store = CartStore()
        let coffee = CafeMenuItem(id: 1, name: "Cappuccino", price: 150, category: "Coffee", isAvailable: true)
        let unavailable = CafeMenuItem(id: 2, name: "Sold Out", price: 200, category: "Coffee", isAvailable: false)

        store.add(coffee, quantity: 2)
        store.add(unavailable, quantity: 1)

        XCTAssertEqual(store.totalQuantity, 2)
        XCTAssertEqual(store.totalAmount, 300, accuracy: 0.01)

        store.updateQuantity(for: 1, delta: -1)
        XCTAssertEqual(store.totalQuantity, 1)
        XCTAssertEqual(store.totalAmount, 150, accuracy: 0.01)

        store.clear()
        XCTAssertTrue(store.items.isEmpty)
    }
}
