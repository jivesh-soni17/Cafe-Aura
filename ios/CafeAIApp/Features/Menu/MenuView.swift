import SwiftUI

struct MenuView: View {
    @StateObject private var viewModel: MenuViewModel
    @ObservedObject var cartStore: CartStore
    @ObservedObject var configStore: AppConfigStore
    @ObservedObject var authStore: AuthStore
    let service: CafeService
    let onOpenCart: () -> Void

    @Namespace private var categoryNamespace
    @State private var sharedText: String?
    @State private var showAuthSheet = false

    init(
        service: CafeService,
        cartStore: CartStore,
        configStore: AppConfigStore,
        authStore: AuthStore = .shared,
        onOpenCart: @escaping () -> Void = {}
    ) {
        self.service = service
        _viewModel = StateObject(wrappedValue: MenuViewModel(service: service))
        self.cartStore = cartStore
        self.configStore = configStore
        self.authStore = authStore
        self.onOpenCart = onOpenCart
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !configStore.cafeTagline.isEmpty {
                        expressHeaderPill
                    }

                    if !configStore.banners.isEmpty {
                        promoBannerCarousel
                    }

                    categoryStrip

                    if let error = viewModel.errorMessage {
                        errorBanner(error)
                    } else if viewModel.isLoading && viewModel.items.isEmpty {
                        skeletonList
                    } else if viewModel.filteredItems.isEmpty {
                        Text("No matching items available.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 160)
                    } else {
                        LazyVStack(spacing: 14) {
                            ForEach(viewModel.filteredItems) { item in
                                ZomatoBlinkitMenuCard(
                                    item: item,
                                    quantityInCart: quantity(for: item.id),
                                    formatPrice: configStore.formatPrice,
                                    fallbackIcon: configStore.iconName(for: item.category),
                                    onAdd: {
                                        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
                                            cartStore.add(item)
                                        }
                                        FirebaseManager.shared.logEvent("add_to_cart", parameters: ["item_name": item.name, "price": item.price])
                                    },
                                    onIncrement: {
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                                            cartStore.updateQuantity(for: item.id, delta: 1)
                                        }
                                    },
                                    onDecrement: {
                                        withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                                            cartStore.updateQuantity(for: item.id, delta: -1)
                                        }
                                    },
                                    onShare: {
                                        sharedText = "Try \(item.name) at \(configStore.cafeName) for \(configStore.formatPrice(item.price))!"
                                    }
                                )
                                .transition(.opacity.combined(with: .scale(scale: 0.97)))
                            }
                        }
                        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: viewModel.selectedCategory)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, cartStore.totalQuantity > 0 ? 96 : 24)
            }

            if cartStore.totalQuantity > 0 {
                floatingCartBar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: cartStore.totalQuantity > 0)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(configStore.cafeName)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAuthSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: authStore.isLoggedIn ? "person.crop.circle.fill" : "person.crop.circle")
                        Text(authStore.displayName)
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(Capsule())
                }
            }
        }
        .searchable(text: $viewModel.searchText, prompt: "Search coffee, cold brew, wraps...")
        .refreshable {
            async let cfg: () = configStore.load()
            async let menu: () = viewModel.loadMenu()
            _ = await (cfg, menu)
        }
        .task {
            if !configStore.isLoaded {
                await configStore.load()
            }
            if viewModel.items.isEmpty {
                await viewModel.loadMenu()
            }
        }
        .sheet(isPresented: $showAuthSheet) {
            NavigationStack {
                AuthView(
                    service: service,
                    authStore: authStore,
                    configStore: configStore,
                    allowGuestButton: false
                ) {
                    showAuthSheet = false
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Close") { showAuthSheet = false }
                    }
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { sharedText != nil },
            set: { if !$0 { sharedText = nil } }
        )) {
            if let text = sharedText {
                ShareSheetBridge(items: [text])
            }
        }
    }

    private func quantity(for itemID: Int) -> Int {
        cartStore.items.first(where: { $0.menuItem.id == itemID })?.quantity ?? 0
    }

    private var expressHeaderPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "bolt.fill")
                .foregroundStyle(.yellow)
            Text(configStore.cafeTagline)
                .font(.caption.weight(.bold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.12))
        .clipShape(Capsule())
    }

    private var promoBannerCarousel: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(configStore.banners) { banner in
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            viewModel.selectedCategory = banner.filterCategory
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(banner.badgeText)
                                .font(.caption2.weight(.heavy))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.22))
                                .clipShape(Capsule())
                            Text(banner.title)
                                .font(.headline.bold())
                            Text(banner.subtitle)
                                .font(.caption)
                                .opacity(0.9)
                                .lineLimit(2)
                        }
                        .foregroundStyle(.white)
                        .padding(16)
                        .frame(width: 265, alignment: .leading)
                        .background(
                            LinearGradient(
                                colors: [Color(hex: banner.accentHex), Color(hex: banner.accentHex).opacity(0.75)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                    }
                    .buttonStyle(ScaleBounceButtonStyle())
                }
            }
        }
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(viewModel.categories(from: configStore.categories), id: \.self) { cat in
                    let isSelected = viewModel.selectedCategory == cat
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) {
                            viewModel.selectedCategory = cat
                        }
                    } label: {
                        Text(cat)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(Color.accentColor)
                                        .matchedGeometryEffect(id: "catPill", in: categoryNamespace)
                                } else {
                                    Capsule()
                                        .fill(Color(.secondarySystemGroupedBackground))
                                }
                            }
                            .foregroundStyle(isSelected ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 2)
        }
    }

    private var skeletonList: some View {
        VStack(spacing: 14) {
            ForEach(0..<4, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color(.secondarySystemGroupedBackground))
                    .frame(height: 112)
                    .overlay(ProgressView())
            }
        }
    }

    private var floatingCartBar: some View {
        Button(action: onOpenCart) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(cartStore.totalQuantity) \(cartStore.totalQuantity == 1 ? "ITEM" : "ITEMS") • \(configStore.formatPrice(cartStore.totalAmount))")
                        .font(.subheadline.weight(.bold))
                    Text("Checkout via UPI / Card / COD")
                        .font(.caption2)
                        .opacity(0.9)
                }
                Spacer()
                HStack(spacing: 4) {
                    Text("View Cart")
                        .font(.subheadline.weight(.bold))
                    Image(systemName: "arrow.right")
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .background(Color(red: 0.11, green: 0.50, blue: 0.29))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
            .padding(.horizontal)
            .padding(.bottom, 10)
        }
        .buttonStyle(ScaleBounceButtonStyle())
    }

    private func errorBanner(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Backend Offline", systemImage: "wifi.exclamationmark")
                .font(.headline)
            Text("\(message)\n\nMake sure server is running or update API URL in the Settings tab.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Retry") {
                Task {
                    await configStore.load()
                    await viewModel.loadMenu()
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

private struct ZomatoBlinkitMenuCard: View {
    let item: CafeMenuItem
    let quantityInCart: Int
    let formatPrice: (Double) -> String
    let fallbackIcon: String
    let onAdd: () -> Void
    let onIncrement: () -> Void
    let onDecrement: () -> Void
    let onShare: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    VegIndicator(isVeg: item.isVeg)
                    if !item.tag.isEmpty {
                        Text(item.tag.uppercased())
                            .font(.caption2.weight(.heavy))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16))
                            .foregroundStyle(.orange)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    Spacer()
                }

                Text(item.name)
                    .font(.headline)

                HStack(spacing: 8) {
                    Label(String(format: "%.1f", item.rating), systemImage: "star.fill")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(red: 0.14, green: 0.55, blue: 0.30))
                        .clipShape(RoundedRectangle(cornerRadius: 5))

                    Label("\(item.prepTimeMins) mins", systemImage: "clock")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(formatPrice(item.price))
                        .font(.title3.bold())
                    if let orig = item.originalPrice, orig > item.price {
                        Text(formatPrice(orig))
                            .font(.caption)
                            .strikethrough()
                            .foregroundStyle(.secondary)
                    }
                    if let off = item.discountPercent, off > 0 {
                        Text("\(off)% OFF")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(.blue)
                    }
                }

                if !item.description.isEmpty {
                    Text(item.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let url = APIConstants.resolveMediaURL(item.imageURL) {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable().scaledToFill()
                                default:
                                    fallbackTile
                                }
                            }
                        } else {
                            fallbackTile
                        }
                    }
                    .frame(width: 94, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                    Button(action: onShare) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.caption2)
                            .padding(5)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }
                    .padding(4)
                }

                if quantityInCart == 0 {
                    Button(action: onAdd) {
                        Text("ADD")
                            .font(.caption.weight(.heavy))
                            .frame(width: 84, height: 30)
                            .background(Color.accentColor.opacity(0.12))
                            .foregroundStyle(Color.accentColor)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.accentColor, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(ScaleBounceButtonStyle())
                } else {
                    HStack(spacing: 0) {
                        Button(action: onDecrement) {
                            Image(systemName: "minus")
                                .font(.caption.bold())
                                .frame(width: 28, height: 30)
                        }
                        Text("\(quantityInCart)")
                            .font(.caption.bold())
                            .frame(width: 28, height: 30)
                            .contentTransition(.numericText())
                        Button(action: onIncrement) {
                            Image(systemName: "plus")
                                .font(.caption.bold())
                                .frame(width: 28, height: 30)
                        }
                    }
                    .foregroundStyle(.white)
                    .background(Color.accentColor)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var fallbackTile: some View {
        ZStack {
            LinearGradient(
                colors: [Color.accentColor.opacity(0.22), Color.orange.opacity(0.12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: fallbackIcon)
                .font(.title)
                .foregroundStyle(Color.accentColor)
        }
    }
}

private struct ScaleBounceButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

private struct VegIndicator: View {
    let isVeg: Bool

    var body: some View {
        let color: Color = isVeg ? .green : .red
        ZStack {
            RoundedRectangle(cornerRadius: 3)
                .stroke(color, lineWidth: 1.5)
                .frame(width: 14, height: 14)
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
        }
    }
}

private extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
