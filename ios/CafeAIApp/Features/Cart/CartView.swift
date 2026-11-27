import SwiftUI

struct CartView: View {
    let service: CafeService
    @ObservedObject var cartStore: CartStore
    @ObservedObject var configStore: AppConfigStore
    @ObservedObject var authStore: AuthStore
    let onOrderPlaced: () -> Void

    @State private var customerName = ""
    @State private var customerPhone = ""
    @State private var deliveryAddress = "Counter Pickup"
    @State private var notes = ""
    @State private var isSubmitting = false
    @State private var alertMessage: String?

    @StateObject private var locationManager = LocationManager()
    @State private var activePaymentSession: PaymentSessionData?
    @State private var trackingOrderID: Int?

    var body: some View {
        List {
            if cartStore.items.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "bag")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("Your cart is empty")
                            .font(.headline)
                        Text("Add items from Menu or ask Voice AI Barista for a combo.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                }
            } else {
                Section("Items") {
                    ForEach(cartStore.items) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.menuItem.name)
                                    .font(.headline)
                                Text("\(configStore.formatPrice(entry.menuItem.price)) each")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Stepper("\(entry.quantity)", value: Binding(
                                get: { entry.quantity },
                                set: { newVal in
                                    cartStore.updateQuantity(for: entry.id, delta: newVal - entry.quantity)
                                }
                            ), in: 0...25)
                            .labelsHidden()
                            Text("\(entry.quantity)x  \(configStore.formatPrice(entry.lineTotal))")
                                .font(.subheadline.weight(.semibold))
                                .frame(minWidth: 74, alignment: .trailing)
                        }
                    }
                }

                Section("Delivery / Pickup Details") {
                    TextField("Your Name (required)", text: $customerName)
                    TextField("Phone Number (optional)", text: $customerPhone)
                        .keyboardType(.phonePad)
                    TextField("Delivery Address / Table / Pickup", text: $deliveryAddress)
                    Button {
                        locationManager.requestCurrentLocation()
                    } label: {
                        HStack {
                            Image(systemName: locationManager.currentCoordinate != nil ? "location.fill" : "location")
                            Text(locationManager.isLocating ? "Detecting GPS..." : (locationManager.currentCoordinate != nil ? "GPS Location Attached" : "Use Current GPS Location"))
                        }
                        .font(.caption.weight(.semibold))
                    }
                    if let locErr = locationManager.errorMessage {
                        Text(locErr)
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                    TextField("Cooking instructions (e.g. extra hot, less ice)", text: $notes)
                }

                Section {
                    HStack {
                        Text("Grand Total")
                            .font(.headline)
                        Spacer()
                        Text(configStore.formatPrice(cartStore.totalAmount))
                            .font(.title3.bold())
                            .foregroundStyle(Color.accentColor)
                    }

                    Button {
                        Task { await startPaymentFlow() }
                    } label: {
                        if isSubmitting {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Label("Proceed to Pay \(configStore.formatPrice(cartStore.totalAmount))", systemImage: "lock.shield.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.11, green: 0.50, blue: 0.29))
                    .disabled(isSubmitting)
                }
            }
        }
        .onAppear {
            if customerName.isEmpty, let session = authStore.session {
                customerName = session.name
                if customerPhone.isEmpty { customerPhone = session.phone }
            }
        }
        .onChange(of: locationManager.resolvedAddress) { newAddress in
            if !newAddress.isEmpty {
                deliveryAddress = newAddress
            }
        }
        .sheet(item: $activePaymentSession) { session in
            if let url = URL(string: session.checkoutURL) {
                PaymentWebViewBridge(url: url) { status, method, _ in
                    let orderID = session.orderID
                    activePaymentSession = nil
                    if status == "success" {
                        HapticBridge.success()
                        FirebaseManager.shared.logEvent("purchase", parameters: ["order_id": orderID, "method": method, "value": session.amount])
                        cartStore.clear()
                        notes = ""
                        trackingOrderID = orderID
                    } else if status == "failed" {
                        alertMessage = "Payment failed via \(method). Your order #\(orderID) was saved — please retry payment."
                    } else {
                        alertMessage = "Payment cancelled. You can retry anytime."
                    }
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { trackingOrderID != nil },
            set: { if !$0 {
                trackingOrderID = nil
                onOrderPlaced()
            } }
        )) {
            if let oid = trackingOrderID {
                NavigationStack {
                    LiveOrderTrackingView(
                        orderID: oid,
                        service: service,
                        configStore: configStore,
                        cartStore: cartStore,
                        onReorderCompleted: {
                            trackingOrderID = nil
                        }
                    )
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") {
                                trackingOrderID = nil
                                onOrderPlaced()
                            }
                        }
                    }
                }
            }
        }
        .alert("Checkout Notice", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func startPaymentFlow() async {
        let name = customerName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            alertMessage = "Please enter your name before checkout."
            return
        }
        isSubmitting = true
        FirebaseManager.shared.logEvent("begin_checkout", parameters: ["value": cartStore.totalAmount])
        do {
            let order = try await service.placeOrder(
                customerName: name,
                customerPhone: customerPhone,
                deliveryAddress: deliveryAddress,
                deliveryLat: locationManager.currentCoordinate?.latitude,
                deliveryLng: locationManager.currentCoordinate?.longitude,
                notes: notes,
                items: cartStore.items
            )
            let session = try await service.createPaymentSession(orderID: order.id)
            activePaymentSession = session
        } catch {
            alertMessage = error.localizedDescription
        }
        isSubmitting = false
    }
}
