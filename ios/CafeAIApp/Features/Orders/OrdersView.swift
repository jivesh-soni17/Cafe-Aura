import SwiftUI

struct OrdersView: View {
    @StateObject private var viewModel: OrdersViewModel
    let service: CafeService
    @ObservedObject var cartStore: CartStore
    @ObservedObject var configStore: AppConfigStore
    let onOpenCart: () -> Void

    init(
        service: CafeService,
        cartStore: CartStore,
        configStore: AppConfigStore,
        onOpenCart: @escaping () -> Void = {}
    ) {
        _viewModel = StateObject(wrappedValue: OrdersViewModel(service: service))
        self.service = service
        self.cartStore = cartStore
        self.configStore = configStore
        self.onOpenCart = onOpenCart
    }

    private var activeOrders: [CafeOrder] {
        viewModel.orders.filter { $0.status != "Completed" && $0.status != "Cancelled" }
    }

    private var pastOrders: [CafeOrder] {
        viewModel.orders.filter { $0.status == "Completed" || $0.status == "Cancelled" }
    }

    var body: some View {
        List {
            if let error = viewModel.errorMessage {
                Section {
                    Text(error).foregroundStyle(.red)
                    Button("Retry") { Task { await viewModel.loadOrders() } }
                }
            } else if viewModel.orders.isEmpty && !viewModel.isLoading {
                Section {
                    Text("No orders placed yet. Place one from Cart!")
                        .foregroundStyle(.secondary)
                }
            } else {
                if !activeOrders.isEmpty {
                    Section("Live Active Orders") {
                        ForEach(activeOrders) { order in
                            NavigationLink {
                                LiveOrderTrackingView(
                                    orderID: order.id,
                                    service: service,
                                    configStore: configStore,
                                    cartStore: cartStore,
                                    onReorderCompleted: onOpenCart
                                )
                            } label: {
                                OrderHistoryRow(order: order, configStore: configStore, isActive: true, onReorder: nil)
                            }
                        }
                    }
                }

                if !pastOrders.isEmpty {
                    Section("Order History") {
                        ForEach(pastOrders) { order in
                            NavigationLink {
                                LiveOrderTrackingView(
                                    orderID: order.id,
                                    service: service,
                                    configStore: configStore,
                                    cartStore: cartStore,
                                    onReorderCompleted: onOpenCart
                                )
                            } label: {
                                OrderHistoryRow(order: order, configStore: configStore, isActive: false) {
                                    reorder(order)
                                }
                            }
                        }
                    }
                }
            }
        }
        .refreshable {
            await viewModel.loadOrders()
        }
        .onAppear {
            Task { await viewModel.loadOrders() }
        }
        .task {
            await viewModel.loadOrders()
        }
    }

    private func reorder(_ order: CafeOrder) {
        for line in order.items {
            let item = CafeMenuItem(
                id: line.menuItemID,
                name: line.name,
                price: line.unitPrice,
                category: "Reorder",
                isAvailable: true
            )
            cartStore.add(item, quantity: line.quantity)
        }
        HapticBridge.success()
        onOpenCart()
    }
}

private struct OrderHistoryRow: View {
    let order: CafeOrder
    let configStore: AppConfigStore
    let isActive: Bool
    let onReorder: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Order #\(order.id) • \(order.customerName)")
                    .font(.headline)
                Spacer()
                StatusPill(status: order.status)
            }

            ForEach(order.items, id: \.menuItemID) { line in
                Text("\(line.quantity)x \(line.name) — \(configStore.formatPrice(line.lineTotal))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("\(order.paymentStatus)\(order.paymentMethod.isEmpty ? "" : " (\(order.paymentMethod))")")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(order.paymentStatus == "Paid" ? .green : .secondary)

                Spacer()

                Text(configStore.formatPrice(order.totalAmount))
                    .font(.subheadline.bold())
            }

            if isActive {
                Label("Tap to Track Live • ETA \(max(1, order.etaMinutes)) mins", systemImage: "bicycle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            } else {
                if order.status == "Cancelled" && !order.cancelReason.isEmpty {
                    Text("Cancelled: \(order.cancelReason)")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if let onReorder {
                    Button("Reorder in 1 Tap", action: onReorder)
                        .font(.caption.weight(.bold))
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct StatusPill: View {
    let status: String

    var color: Color {
        switch status {
        case "Completed": return .green
        case "Confirmed": return .teal
        case "Out for Delivery": return .purple
        case "Preparing": return .orange
        case "Cancelled": return .red
        default: return .blue
        }
    }

    var body: some View {
        Text(status)
            .font(.caption2.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}
