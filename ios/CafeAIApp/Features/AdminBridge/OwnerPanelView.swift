import SwiftUI

@MainActor
final class OwnerPanelViewModel: ObservableObject {
    @Published var apiBaseURL: String = APIConstants.baseURL
    @Published var menuItems: [CafeMenuItem] = []
    @Published var orders: [CafeOrder] = []
    @Published var statusBanner: String?

    @Published var newName: String = ""
    @Published var newPrice: String = ""
    @Published var newCategory: String = ""
    @Published var newCategoryName: String = ""

    @Published var editCafeName: String = ""
    @Published var editTagline: String = ""
    @Published var editCurrency: String = ""

    private let service: CafeService
    private let configStore: AppConfigStore

    init(service: CafeService, configStore: AppConfigStore) {
        self.service = service
        self.configStore = configStore
    }

    func saveBaseURL() {
        APIConstants.baseURL = apiBaseURL
        statusBanner = "API Base URL updated to \(APIConstants.baseURL)"
        Task { await configStore.load() }
    }

    func syncBrandingFields() {
        if editCafeName.isEmpty { editCafeName = configStore.cafeName }
        if editTagline.isEmpty { editTagline = configStore.cafeTagline }
        if editCurrency.isEmpty { editCurrency = configStore.currencySymbol }
        if newCategory.isEmpty, let first = configStore.categories.first?.name {
            newCategory = first
        }
    }

    func refreshAdminData() async {
        do {
            await configStore.load()
            syncBrandingFields()
            async let menu = service.fetchMenu(includeUnavailable: true)
            async let allOrders = service.fetchOrders()
            menuItems = try await menu
            orders = try await allOrders
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    func saveBranding(token: String) async {
        do {
            try await service.updateCafeSettings(
                cafeName: editCafeName,
                tagline: editTagline,
                currency: editCurrency,
                token: token
            )
            statusBanner = "Cafe branding saved!"
            await configStore.load()
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    func addCategory(token: String) async {
        let trimmed = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let created = try await service.addCategory(name: trimmed, token: token)
            newCategoryName = ""
            newCategory = created.name
            statusBanner = "Category '\(created.name)' added!"
            await refreshAdminData()
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    func addItem(token: String) async {
        let selectedCategory = newCategory.isEmpty ? (configStore.categories.first?.name ?? "") : newCategory
        guard let priceVal = Double(newPrice), !newName.trimmingCharacters(in: .whitespaces).isEmpty, !selectedCategory.isEmpty else {
            statusBanner = "Enter valid item name, price, and category."
            return
        }
        do {
            _ = try await service.addMenuItem(
                name: newName,
                price: priceVal,
                category: selectedCategory,
                description: "",
                token: token
            )
            newName = ""
            newPrice = ""
            statusBanner = "Item added to live menu!"
            await refreshAdminData()
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    func toggleAvailability(_ item: CafeMenuItem, token: String) async {
        do {
            _ = try await service.updateMenuItem(id: item.id, isAvailable: !item.isAvailable, token: token)
            await refreshAdminData()
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    func updateOrderStatus(_ order: CafeOrder, to newStatus: String, token: String) async {
        do {
            _ = try await service.updateOrderStatus(orderID: order.id, status: newStatus, token: token)
            await refreshAdminData()
        } catch {
            statusBanner = error.localizedDescription
        }
    }
}

struct OwnerPanelView: View {
    let service: CafeService
    @StateObject private var viewModel: OwnerPanelViewModel
    @ObservedObject var configStore: AppConfigStore
    @ObservedObject var authStore: AuthStore
    @ObservedObject var themeStore: ThemeStore

    @State private var showWebAdmin = false
    @State private var showLoginSheet = false

    init(
        service: CafeService,
        configStore: AppConfigStore,
        authStore: AuthStore = .shared,
        themeStore: ThemeStore = .shared
    ) {
        self.service = service
        _viewModel = StateObject(wrappedValue: OwnerPanelViewModel(service: service, configStore: configStore))
        self.configStore = configStore
        self.authStore = authStore
        self.themeStore = themeStore
    }

    var body: some View {
        Form {
            Section("Account") {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.accentColor.opacity(0.15))
                            .frame(width: 46, height: 46)
                        Image(systemName: authStore.isOwner ? "crown.fill" : "person.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(authStore.displayName)
                            .font(.headline)
                        Text(authStore.isLoggedIn ? "\(authStore.session?.emailOrUsername ?? "") • \(authStore.session?.role.capitalized ?? "")" : "Not signed in")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if authStore.isLoggedIn {
                        Button("Sign Out", role: .destructive) {
                            authStore.logout()
                        }
                        .font(.caption.weight(.bold))
                    } else {
                        Button("Sign In") {
                            showLoginSheet = true
                        }
                        .buttonStyle(.borderedProminent)
                        .font(.caption.weight(.bold))
                    }
                }
            }

            Section("Appearance & Theme") {
                Picker("App Theme", selection: $themeStore.appearance) {
                    ForEach(AppAppearance.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Voice Assistant") {
                Toggle("Auto-speak AI Barista replies", isOn: $themeStore.autoSpeakReplies)
                Picker("Voice Language", selection: $themeStore.voiceLocale) {
                    Text("English (India)").tag("en-IN")
                    Text("Hindi (India)").tag("hi-IN")
                    Text("English (US)").tag("en-US")
                }
            }

            Section("Firebase & Backend") {
                HStack {
                    Label("Firebase SDK", systemImage: FirebaseManager.shared.isConfigured ? "flame.fill" : "flame")
                        .foregroundStyle(FirebaseManager.shared.isConfigured ? .orange : .secondary)
                    Spacer()
                    Text(FirebaseManager.shared.isConfigured ? "Connected" : "Add GoogleService-Info.plist")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                TextField("API Base URL", text: $viewModel.apiBaseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Save API URL") {
                    viewModel.saveBaseURL()
                }
                if let adminURL = APIConstants.adminWebURL {
                    Button("Open Full Web Admin Panel") {
                        showWebAdmin = true
                    }
                    .foregroundStyle(Color.accentColor)
                    .sheet(isPresented: $showWebAdmin) {
                        SafariViewBridge(url: adminURL)
                    }
                }
            }

            if let banner = viewModel.statusBanner {
                Section {
                    Text(banner)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if let ownerToken = authStore.ownerToken {
                Section("Owner: Cafe Branding") {
                    TextField("Cafe Name", text: $viewModel.editCafeName)
                    TextField("Express Tagline", text: $viewModel.editTagline)
                    TextField("Currency Symbol", text: $viewModel.editCurrency)
                    Button("Save Branding") {
                        Task { await viewModel.saveBranding(token: ownerToken) }
                    }
                }

                Section("Owner: Add Category") {
                    HStack {
                        TextField("New category name", text: $viewModel.newCategoryName)
                        Button("Add") {
                            Task { await viewModel.addCategory(token: ownerToken) }
                        }
                    }
                }

                Section("Owner: Quick Add Menu Item") {
                    TextField("Item Name", text: $viewModel.newName)
                    TextField("Price (\(configStore.currencySymbol))", text: $viewModel.newPrice)
                        .keyboardType(.decimalPad)
                    if !configStore.categories.isEmpty {
                        Picker("Category", selection: $viewModel.newCategory) {
                            ForEach(configStore.categories) { cat in
                                Text(cat.name).tag(cat.name)
                            }
                        }
                    }
                    Button("Add to Menu") {
                        Task { await viewModel.addItem(token: ownerToken) }
                    }
                }

                Section("Owner: Toggle Menu Availability") {
                    ForEach(viewModel.menuItems) { item in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.name).font(.subheadline.bold())
                                Text("\(configStore.formatPrice(item.price)) • \(item.category)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { item.isAvailable },
                                set: { _ in Task { await viewModel.toggleAvailability(item, token: ownerToken) } }
                            ))
                            .labelsHidden()
                        }
                    }
                }

                Section("Owner: Live Order Status") {
                    ForEach(viewModel.orders) { order in
                        HStack {
                            VStack(alignment: .leading) {
                                Text("#\(order.id) \(order.customerName)")
                                    .font(.subheadline.bold())
                                Text("\(order.status) • \(order.paymentStatus) • \(configStore.formatPrice(order.totalAmount))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !configStore.orderStatuses.isEmpty {
                                Menu(order.status) {
                                    ForEach(configStore.orderStatuses, id: \.self) { st in
                                        Button(st) {
                                            Task { await viewModel.updateOrderStatus(order, to: st, token: ownerToken) }
                                        }
                                    }
                                }
                                .buttonStyle(.bordered)
                                .font(.caption)
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showLoginSheet) {
            NavigationStack {
                AuthView(
                    service: service,
                    authStore: authStore,
                    configStore: configStore,
                    allowGuestButton: false
                ) {
                    showLoginSheet = false
                    if authStore.isOwner {
                        Task { await viewModel.refreshAdminData() }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Close") { showLoginSheet = false }
                    }
                }
            }
        }
        .task {
            if !configStore.isLoaded {
                await configStore.load()
            }
            viewModel.syncBrandingFields()
            if authStore.isOwner {
                await viewModel.refreshAdminData()
            }
        }
    }
}
