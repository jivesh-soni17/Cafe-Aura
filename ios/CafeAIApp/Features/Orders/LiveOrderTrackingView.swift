import SwiftUI

struct LiveOrderTrackingView: View {
    let orderID: Int
    let service: CafeService
    @ObservedObject var configStore: AppConfigStore
    @ObservedObject var cartStore: CartStore = .shared
    @ObservedObject var authStore: AuthStore = .shared
    var onReorderCompleted: () -> Void = {}

    @State private var order: CafeOrder?
    @State private var errorMessage: String?

    @State private var selectedStars: Int = 5
    @State private var reviewText: String = ""
    @State private var isSubmittingReview = false
    @State private var reviewSubmittedBanner: String?
    @State private var shareReceiptText: String?
    @State private var showCancelConfirm = false
    @State private var isCancelling = false
    @State private var cancelError: String?

    private let cancelReasons = ["Ordered by mistake", "Taking too long", "Changed my mind"]
    private let quickFeedbackChips = ["Great Coffee!", "Fast Delivery", "Hot & Fresh", "Loved Packaging"]

    private let steps: [(key: String, title: String, subtitle: String, icon: String)] = [
        ("Pending", "Order Pending", "Awaiting payment or cafe confirmation", "clock.badge.questionmark"),
        ("Confirmed", "Order Confirmed", "Cafe accepted — queued for barista", "checkmark.seal.fill"),
        ("Preparing", "Brewing & Packing", "Barista is preparing fresh items", "flame.fill"),
        ("Out for Delivery", "On the Way / Ready", "Heading to your table or address", "bicycle"),
        ("Completed", "Delivered & Completed", "Enjoy your order from Cafe Aura!", "hand.thumbsup.fill")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if let order {
                    if order.status != "Cancelled" {
                        LiveLocationMapView(order: order)
                    }
                    etaHeroCard(order)
                    if order.status == "Out for Delivery" || order.status == "Preparing" {
                        riderCard(order)
                    }
                    progressTimeline(order)

                    if order.status == "Completed" {
                        completedPostProcessCard(order)
                    } else if order.status == "Cancelled" {
                        cancelledSummaryCard(order)
                    }

                    if canCancel(order.status) {
                        Button(role: .destructive) {
                            showCancelConfirm = true
                        } label: {
                            if isCancelling {
                                ProgressView().frame(maxWidth: .infinity)
                            } else {
                                Label("Cancel Order", systemImage: "xmark.circle.fill")
                                    .font(.subheadline.bold())
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .disabled(isCancelling)
                    }

                    if let cancelError {
                        Text(cancelError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    if let ownerToken = authStore.ownerToken,
                       order.status != "Completed",
                       order.status != "Cancelled",
                       let nextStatus = nextStage(after: order.status) {
                        Button {
                            Task {
                                _ = try? await service.updateOrderStatus(orderID: order.id, status: nextStatus, token: ownerToken)
                                self.order = try? await service.fetchOrderDetail(id: orderID)
                            }
                        } label: {
                            Label("Owner: Move to \(nextStatus)", systemImage: "forward.fill")
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    paymentReceiptCard(order)
                    itemsSummaryCard(order)
                } else if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .padding()
                } else {
                    ProgressView("Loading live tracker...")
                        .frame(maxWidth: .infinity, minHeight: 240)
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Track Order #\(orderID)")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await pollOrderLoop()
        }
        .sheet(isPresented: Binding(
            get: { shareReceiptText != nil },
            set: { if !$0 { shareReceiptText = nil } }
        )) {
            if let text = shareReceiptText {
                ShareSheetBridge(items: [text])
            }
        }
        .confirmationDialog("Cancel Order #\(orderID)?", isPresented: $showCancelConfirm, titleVisibility: .visible) {
            ForEach(cancelReasons, id: \.self) { reason in
                Button(reason, role: .destructive) {
                    Task { await performCancel(reason: reason) }
                }
            }
            Button("Keep Order", role: .cancel) {}
        } message: {
            Text("Paid orders will automatically be marked for refund.")
        }
    }

    private func canCancel(_ status: String) -> Bool {
        status == "Pending" || status == "Confirmed" || status == "Preparing"
    }

    private func performCancel(reason: String) async {
        isCancelling = true
        cancelError = nil
        do {
            let updated = try await service.cancelOrder(orderID: orderID, reason: reason)
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                order = updated
            }
            HapticBridge.lightImpact()
        } catch {
            cancelError = error.localizedDescription
        }
        isCancelling = false
    }

    private func cancelledSummaryCard(_ order: CafeOrder) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Order Cancelled", systemImage: "xmark.octagon.fill")
                .font(.headline)
                .foregroundStyle(.red)
            if !order.cancelReason.isEmpty {
                Text("Reason: \(order.cancelReason)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if order.paymentStatus == "Refunded" {
                Text("Your online payment has been marked for refund.")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            }
            Button {
                for line in order.items {
                    cartStore.add(
                        CafeMenuItem(id: line.menuItemID, name: line.name, price: line.unitPrice, category: "Reorder", isAvailable: true),
                        quantity: line.quantity
                    )
                }
                HapticBridge.success()
                onReorderCompleted()
            } label: {
                Label("Reorder Items", systemImage: "arrow.clockwise")
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func pollOrderLoop() async {
        while !Task.isCancelled {
            do {
                let fetched = try await service.fetchOrderDetail(id: orderID)
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    order = fetched
                }
                if let existingRating = fetched.customerRating {
                    selectedStars = existingRating
                    reviewText = fetched.customerReview
                }
                errorMessage = nil
                if fetched.status == "Completed" || fetched.status == "Cancelled" {
                    break
                }
            } catch {
                errorMessage = error.localizedDescription
            }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
        }
    }

    private func activeStepIndex(for status: String) -> Int {
        switch status {
        case "Pending": return 0
        case "Confirmed": return 1
        case "Preparing": return 2
        case "Out for Delivery": return 3
        case "Completed": return 4
        default: return -1
        }
    }

    private func nextStage(after status: String) -> String? {
        switch status {
        case "Pending": return "Confirmed"
        case "Confirmed": return "Preparing"
        case "Preparing": return "Out for Delivery"
        case "Out for Delivery": return "Completed"
        default: return nil
        }
    }

    private func heroTitle(for status: String) -> String {
        switch status {
        case "Pending": return "Payment Pending"
        case "Confirmed": return "Order Confirmed"
        case "Preparing": return "Brewing & Packing"
        case "Out for Delivery": return "On the Way / Ready"
        case "Completed": return "Order Completed"
        case "Cancelled": return "Order Cancelled"
        default: return status
        }
    }

    private func etaHeroCard(_ order: CafeOrder) -> some View {
        let gradientColors: [Color] = {
            if order.status == "Cancelled" {
                return [.red, .red.opacity(0.75)]
            }
            if order.status == "Pending" {
                return [.orange, Color(red: 0.75, green: 0.35, blue: 0.08)]
            }
            return [Color(red: 0.11, green: 0.50, blue: 0.29), Color(red: 0.08, green: 0.36, blue: 0.21)]
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(heroTitle(for: order.status))
                        .font(.title2.bold())
                    Text(order.deliveryAddress)
                        .font(.caption)
                        .opacity(0.9)
                }
                Spacer()
                if order.status != "Completed" && order.status != "Cancelled" {
                    VStack(spacing: 2) {
                        Text("\(max(1, order.etaMinutes))")
                            .font(.title2.bold())
                        Text("mins")
                            .font(.caption2.bold())
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.22))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                } else if order.status == "Completed" {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.largeTitle)
                }
            }

            if order.status != "Cancelled" {
                let idx = max(0, activeStepIndex(for: order.status))
                ProgressView(value: Double(idx + 1), total: Double(steps.count))
                    .tint(.white)
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(
            LinearGradient(colors: gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func riderCard(_ order: CafeOrder) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.16))
                    .frame(width: 44, height: 44)
                Image(systemName: "bicycle")
                    .font(.headline)
                    .foregroundStyle(.green)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(order.riderName)
                    .font(.subheadline.weight(.bold))
                Text(order.status == "Out for Delivery" ? "On the way to your location" : "Assigned • Picking up at Cafe Aura")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !order.riderPhone.isEmpty,
               let telURL = URL(string: "tel://\(order.riderPhone.filter { $0.isNumber || $0 == "+" })") {
                Link(destination: telURL) {
                    Image(systemName: "phone.fill")
                        .padding(10)
                        .background(Color.green.opacity(0.15))
                        .foregroundStyle(.green)
                        .clipShape(Circle())
                }
                .accessibilityLabel("Call delivery partner")
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func progressTimeline(_ order: CafeOrder) -> some View {
        let currentIdx = activeStepIndex(for: order.status)
        return VStack(alignment: .leading, spacing: 16) {
            Text("Live Order Status")
                .font(.headline)
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                let isDone = index <= currentIdx
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(isDone ? Color.green : Color.gray.opacity(0.2))
                            .frame(width: 34, height: 34)
                        Image(systemName: step.icon)
                            .font(.caption.bold())
                            .foregroundStyle(isDone ? .white : .secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title)
                            .font(.subheadline.weight(isDone ? .bold : .medium))
                            .foregroundStyle(isDone ? .primary : .secondary)
                        Text(step.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if index == currentIdx && order.status != "Completed" {
                        Text("LIVE")
                            .font(.caption2.weight(.heavy))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.green.opacity(0.16))
                            .foregroundStyle(.green)
                            .clipShape(Capsule())
                    }
                }
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func completedPostProcessCard(_ order: CafeOrder) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "sparkles")
                    .foregroundStyle(.orange)
                Text(order.customerRating != nil ? "Thanks for your feedback!" : "Rate Your Order Experience")
                    .font(.headline)
            }

            HStack(spacing: 10) {
                ForEach(1...5, id: \.self) { star in
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.65)) {
                            selectedStars = star
                        }
                        HapticBridge.lightImpact()
                    } label: {
                        Image(systemName: star <= selectedStars ? "star.fill" : "star")
                            .font(.title2)
                            .foregroundStyle(star <= selectedStars ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if order.customerRating == nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickFeedbackChips, id: \.self) { chip in
                            Button(chip) {
                                reviewText = chip
                            }
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(reviewText == chip ? Color.accentColor : Color.accentColor.opacity(0.12))
                            .foregroundStyle(reviewText == chip ? .white : Color.accentColor)
                            .clipShape(Capsule())
                        }
                    }
                }

                TextField("Write a quick review (optional)", text: $reviewText)
                    .textFieldStyle(.roundedBorder)

                Button {
                    Task { await submitReview(orderID: order.id) }
                } label: {
                    if isSubmittingReview {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Submit Rating")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSubmittingReview)
            } else if !order.customerReview.isEmpty {
                Text("\"\(order.customerReview)\"")
                    .font(.caption)
                    .italic()
                    .foregroundStyle(.secondary)
            }

            if let reviewSubmittedBanner {
                Text(reviewSubmittedBanner)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            }

            Divider()

            HStack(spacing: 10) {
                Button {
                    let itemLines = order.items.map { "\($0.quantity)x \($0.name) (\(configStore.formatPrice($0.lineTotal)))" }.joined(separator: "\n")
                    shareReceiptText = """
                    \(configStore.cafeName) — Order Receipt #\(order.id)
                    Customer: \(order.customerName)
                    Status: \(order.status)
                    Payment: \(order.paymentStatus) (\(order.paymentMethod))
                    \(itemLines)
                    Total: \(configStore.formatPrice(order.totalAmount))
                    """
                } label: {
                    Label("Share Receipt", systemImage: "square.and.arrow.up")
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    for line in order.items {
                        cartStore.add(
                            CafeMenuItem(id: line.menuItemID, name: line.name, price: line.unitPrice, category: "Reorder", isAvailable: true),
                            quantity: line.quantity
                        )
                    }
                    HapticBridge.success()
                    onReorderCompleted()
                } label: {
                    Label("Reorder", systemImage: "arrow.clockwise")
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func submitReview(orderID: Int) async {
        isSubmittingReview = true
        do {
            let updated = try await service.rateOrder(orderID: orderID, rating: selectedStars, review: reviewText)
            withAnimation {
                order = updated
                reviewSubmittedBanner = "Rating saved! Thank you."
            }
            HapticBridge.success()
        } catch {
            reviewSubmittedBanner = error.localizedDescription
        }
        isSubmittingReview = false
    }

    private func paymentReceiptCard(_ order: CafeOrder) -> some View {
        HStack {
            Image(systemName: order.paymentStatus == "Paid" ? "checkmark.shield.fill" : "banknote.fill")
                .foregroundStyle(order.paymentStatus == "Paid" ? .green : .orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Payment: \(order.paymentStatus) \(order.paymentMethod.isEmpty ? "" : "• \(order.paymentMethod)")")
                    .font(.subheadline.weight(.semibold))
                if !order.paymentTxnID.isEmpty {
                    Text("Ref: \(order.paymentTxnID)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(configStore.formatPrice(order.totalAmount))
                .font(.headline)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func itemsSummaryCard(_ order: CafeOrder) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Order Items")
                .font(.headline)
            ForEach(order.items, id: \.menuItemID) { line in
                HStack {
                    Text("\(line.quantity)x \(line.name)")
                        .font(.subheadline)
                    Spacer()
                    Text(configStore.formatPrice(line.lineTotal))
                        .font(.subheadline.weight(.semibold))
                }
            }
            if !order.notes.isEmpty {
                Divider()
                Text("Instructions: \(order.notes)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
