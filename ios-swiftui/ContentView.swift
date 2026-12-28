import SwiftUI

enum MainTab: Int, CaseIterable, Identifiable, Hashable {
    case recipes = 0
    case inventory = 1
    case expiry = 2
    case profile = 3
    case ai = 4

    static let mainTabs: [MainTab] = [.recipes, .inventory, .expiry, .profile]

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .recipes: return "配方"
        case .inventory: return "仓库"
        case .expiry: return "效期"
        case .profile: return "我的"
        case .ai: return "AI 助手"
        }
    }

    var systemImage: String {
        switch self {
        case .recipes: return "book.closed"
        case .inventory: return "shippingbox"
        case .expiry: return "calendar.badge.clock"
        case .profile: return "person"
        case .ai: return "sparkles"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: MainTab = .recipes
    @State private var lastMainTab: MainTab = .recipes
    @State private var dragX: CGFloat? = nil
    @State private var showPrep = false

    @State private var recipeSearch = ""
    @State private var recipeFilter = "全部"
    @State private var inventorySearch = ""
    @State private var inventoryFilter = "全部"
    @State private var expirySearch = ""
    @State private var expiryFilter = "全部"

    var body: some View {
        ZStack(alignment: .top) {
            if !store.isCloudSignedIn && !store.offlineGuestMode {
                AuthGateView()
                    .transition(.opacity)
            } else {
                mainTabContainer
                    .transition(.opacity)
            }

            if let toast = store.toast {
                Text(toast.text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(toast.isError ? .white : .primary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background {
                        if toast.isError {
                            Capsule().fill(AppTheme.statusDanger(for: scheme))
                        } else {
                            Capsule().fill(.regularMaterial)
                        }
                    }
                    .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
                    .padding(.top, 12)
                    .allowsHitTesting(false)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .animation(.spring(response: 0.35, dampingFraction: 0.8), value: store.toast)
                    .zIndex(99)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: store.isCloudSignedIn)
        .animation(.easeInOut(duration: 0.22), value: store.offlineGuestMode)
        .tint(AppTheme.brand(for: scheme))
        .toolbarColorScheme(adaptiveStatusBarScheme, for: .navigationBar)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onChange(of: selectedTab) { oldValue, newValue in
            if oldValue != .ai && newValue == .ai {
                lastMainTab = oldValue
            } else if newValue != .ai {
                lastMainTab = newValue
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                store.handleAppDidBecomeActive()
            }
        }
    }

    private func returnFromAI() {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
            selectedTab = lastMainTab
        }
    }

    @ViewBuilder
    private var mainTabContainer: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            nativeLiquidGlassTabView
        } else {
            legacyFloatingTabContainer
        }
        #else
        legacyFloatingTabContainer
        #endif
    }

    // MARK: - iOS 26+ 原生 TabView + 系统 Liquid Glass 分离式 AI 按钮

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var nativeLiquidGlassTabView: some View {
        TabView(selection: $selectedTab) {
            Tab(MainTab.recipes.title, systemImage: MainTab.recipes.systemImage, value: MainTab.recipes) {
                RecipesView(showPrep: $showPrep, searchText: $recipeSearch, selectedFilter: $recipeFilter)
            }

            Tab(MainTab.inventory.title, systemImage: MainTab.inventory.systemImage, value: MainTab.inventory) {
                InventoryView(searchText: $inventorySearch, selectedFilter: $inventoryFilter)
            }
            .badge(store.lowStockCount)

            Tab(MainTab.expiry.title, systemImage: MainTab.expiry.systemImage, value: MainTab.expiry) {
                ExpiryView(searchText: $expirySearch, selectedFilter: $expiryFilter)
            }
            .badge(store.expiryAlertCount)

            Tab(MainTab.profile.title, systemImage: MainTab.profile.systemImage, value: MainTab.profile) {
                ProfileView()
            }

            Tab(value: MainTab.ai, role: .search) {
                AIAssistantView(returnTab: lastMainTab, onReturn: returnFromAI)
            } label: {
                Label(MainTab.ai.title, systemImage: MainTab.ai.systemImage)
            }
        }
        .tint(AppTheme.brand(for: scheme))
        .tabBarMinimizeBehavior(.never)
    }
    #endif

    // MARK: - iOS 17–25 回退：原生材质悬浮胶囊导航栏

    private var legacyFloatingTabContainer: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case .recipes:
                    RecipesView(showPrep: $showPrep, searchText: $recipeSearch, selectedFilter: $recipeFilter)
                case .inventory:
                    InventoryView(searchText: $inventorySearch, selectedFilter: $inventoryFilter)
                case .expiry:
                    ExpiryView(searchText: $expirySearch, selectedFilter: $expiryFilter)
                case .profile:
                    ProfileView()
                case .ai:
                    AIAssistantView(returnTab: lastMainTab, onReturn: returnFromAI)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if selectedTab != .ai {
                HStack(spacing: 12) {
                    SlidingGlassTabBar(
                        selectedTab: $selectedTab,
                        dragX: $dragX,
                        badgeForTab: badgeCount(for:)
                    )

                    Button {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                            selectedTab = .ai
                        }
                    } label: {
                        Image(systemName: "sparkles")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(AppTheme.brand(for: scheme))
                            .frame(width: 56, height: 56)
                            .background(Color(.secondarySystemGroupedBackground), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
                    .accessibilityLabel("AI 门店助手")
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.84), value: selectedTab == .ai)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 根据自定义背景图顶部亮度自适应状态栏文字颜色（亮底黑字，暗底白字）
    private var adaptiveStatusBarScheme: ColorScheme? {
        guard store.customBgImage != nil else { return nil }
        return store.customBgTopIsBright ? .light : .dark
    }

    private func badgeCount(for tab: MainTab) -> Int {
        switch tab {
        case .inventory: return store.lowStockCount
        case .expiry: return store.expiryAlertCount
        default: return 0
        }
    }
}

private struct SlidingGlassTabBar: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var selectedTab: MainTab
    @Binding var dragX: CGFloat?
    let badgeForTab: (MainTab) -> Int

    private let tabs = MainTab.mainTabs
    private let barPadding: CGFloat = 5
    private let barHeight: CGFloat = 56

    var body: some View {
        GeometryReader { geo in
            let innerWidth = max(1, geo.size.width - barPadding * 2)
            let slotWidth = innerWidth / CGFloat(tabs.count)
            let activeOffset = indicatorOffset(slotWidth: slotWidth, innerWidth: innerWidth)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(.secondarySystemGroupedBackground))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.25 : 0.08), radius: 6, x: 0, y: 2)
                    .frame(width: slotWidth, height: barHeight - barPadding * 2)
                    .offset(x: barPadding + activeOffset)
                    .opacity(selectedTab == .ai && dragX == nil ? 0 : 1)
                    .animation(dragX == nil ? .spring(response: 0.26, dampingFraction: 0.82) : nil, value: selectedTab)

                HStack(spacing: 0) {
                    ForEach(tabs) { tab in
                        let isSelected = tab == selectedTab
                        let badge = badgeForTab(tab)

                        ZStack(alignment: .topTrailing) {
                            VStack(spacing: 2) {
                                Image(systemName: tab.systemImage)
                                    .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                                Text(tab.title)
                                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                            }
                            .foregroundStyle(isSelected ? AppTheme.brand(for: scheme) : .secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                            if badge > 0 {
                                Text(badge > 99 ? "99+" : "\(badge)")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .frame(minWidth: 16, minHeight: 16)
                                    .background(
                                        tab == .expiry
                                            ? AppTheme.statusWarning(for: scheme)
                                            : AppTheme.statusDanger(for: scheme),
                                        in: Capsule()
                                    )
                                    .offset(x: -10, y: 4)
                                    .allowsHitTesting(false)
                            }
                        }
                        .frame(width: slotWidth, height: barHeight)
                        .contentShape(Rectangle())
                        .accessibilityLabel(badge > 0 ? "\(tab.title)，\(badge) 项提醒" : tab.title)
                    }
                }
                .padding(.horizontal, barPadding)
            }
            .frame(width: geo.size.width, height: barHeight)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let localX = min(max(0, value.location.x - barPadding), innerWidth - 1)
                        dragX = localX
                        let idx = min(tabs.count - 1, max(0, Int(localX / slotWidth)))
                        if let target = tabs[safe: idx], target != selectedTab {
                            selectedTab = target
                        }
                    }
                    .onEnded { value in
                        let localX = min(max(0, value.location.x - barPadding), innerWidth - 1)
                        let idx = min(tabs.count - 1, max(0, Int(localX / slotWidth)))
                        if let target = tabs[safe: idx] {
                            selectedTab = target
                        }
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                            dragX = nil
                        }
                    }
            )
            .sensoryFeedback(.selection, trigger: selectedTab)
        }
        .frame(height: barHeight)
        .glassControl(in: Capsule(), interactive: false)
    }

    private func indicatorOffset(slotWidth: CGFloat, innerWidth: CGFloat) -> CGFloat {
        if let dragX {
            let clamped = min(max(0, dragX - slotWidth / 2), innerWidth - slotWidth)
            return clamped
        }
        let clampedIdx = min(tabs.count - 1, max(0, selectedTab.rawValue))
        return CGFloat(clampedIdx) * slotWidth
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - 启动全屏登录墙（Launch Login Gate）

private struct AuthGateView: View {
    private enum LoginMethod: String {
        case password
        case emailCode
    }

    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme

    @State private var isRegister = false
    @State private var loginMethod: LoginMethod = .password
    @State private var storeName = ""
    @State private var displayName = ""
    @State private var username = ""
    @State private var password = ""
    @State private var email = ""
    @State private var emailCode = ""
    @State private var sendCooldown = 0
    @State private var sendingCode = false
    @State private var showForgotSheet = false
    @State private var errorMessage = ""
    @State private var submitting = false

    private var canSubmit: Bool {
        if submitting { return false }
        if isRegister {
            return !storeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && password.count >= 6
        }
        if loginMethod == .emailCode {
            return !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && emailCode.trimmingCharacters(in: .whitespacesAndNewlines).count >= 4
        }
        return !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && password.count >= 6
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: scheme == .dark
                    ? [Color.black, Color(red: 0.11, green: 0.09, blue: 0.08)]
                    : [Color(red: 0.99, green: 0.97, blue: 0.94), Color(red: 0.95, green: 0.91, blue: 0.87)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    Spacer(minLength: 28)

                    VStack(spacing: 10) {
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 60, height: 60)
                            .background(AppTheme.brand(for: scheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: AppTheme.brand(for: scheme).opacity(0.35), radius: 14, y: 6)

                        Text("Tea Space")
                            .font(.title2.weight(.bold))

                        Text("门店云同步 · 登录")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(spacing: 14) {
                        Picker("模式", selection: $isRegister) {
                            Text("账号登录").tag(false)
                            Text("创建新门店").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: isRegister) { _, _ in
                            errorMessage = ""
                        }

                        if !isRegister {
                            Picker("登录方式", selection: $loginMethod) {
                                Text("密码登录").tag(LoginMethod.password)
                                Text("邮箱验证码").tag(LoginMethod.emailCode)
                            }
                            .pickerStyle(.segmented)
                            .onChange(of: loginMethod) { _, _ in
                                errorMessage = ""
                            }
                        }

                        if !errorMessage.isEmpty {
                            Text(errorMessage)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(AppTheme.statusDanger(for: scheme))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(AppTheme.statusDanger(for: scheme).opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if isRegister {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("门店名称")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField("例如：南岸奶茶铺", text: $storeName)
                                    .textInputAutocapitalization(.never)
                                    .padding(.horizontal, 12)
                                    .frame(height: 44)
                                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("店长昵称")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField("例如：店长", text: $displayName)
                                    .padding(.horizontal, 12)
                                    .frame(height: 44)
                                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }

                        if !isRegister && loginMethod == .emailCode {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("已绑定邮箱")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField("例如：name@163.com 或 name@qq.com", text: $email)
                                    .keyboardType(.emailAddress)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textContentType(.emailAddress)
                                    .padding(.horizontal, 12)
                                    .frame(height: 44)
                                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("6 位验证码")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 8) {
                                    TextField("请输入验证码", text: $emailCode)
                                        .keyboardType(.numberPad)
                                        .textContentType(.oneTimeCode)
                                        .padding(.horizontal, 12)
                                        .frame(height: 44)
                                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                                    Button {
                                        sendLoginCode()
                                    } label: {
                                        Text(sendCooldown > 0 ? "\(sendCooldown)s" : (sendingCode ? "发送中" : "发送验证码"))
                                            .font(.caption.weight(.semibold))
                                            .frame(minWidth: 78)
                                            .frame(height: 44)
                                            .padding(.horizontal, 8)
                                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    }
                                    .disabled(sendingCode || sendCooldown > 0 || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("账号")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                TextField("3-40 位字母、数字或 . _ @ -", text: $username)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textContentType(.username)
                                    .padding(.horizontal, 12)
                                    .frame(height: 44)
                                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("密码（至少 6 位）")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                SecureField("请输入密码", text: $password)
                                    .textContentType(isRegister ? .newPassword : .password)
                                    .submitLabel(.go)
                                    .onSubmit {
                                        if canSubmit {
                                            submit()
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 44)
                                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                if !password.isEmpty && password.count < 6 {
                                    Text("密码至少需要 6 位")
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.statusDanger(for: scheme))
                                }
                            }
                        }

                        if !isRegister {
                            HStack {
                                Spacer()
                                Button {
                                    showForgotSheet = true
                                } label: {
                                    Text("忘记密码？")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .underline()
                                }
                            }
                        }

                        Button {
                            submit()
                        } label: {
                            HStack(spacing: 8) {
                                if submitting {
                                    ProgressView()
                                        .tint(.white)
                                }
                                Text(isRegister ? "创建门店并登录" : "登录并同步门店数据")
                                    .font(.subheadline.weight(.bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(AppTheme.brand(for: scheme), in: Capsule())
                        }
                        .disabled(!canSubmit)
                        .opacity(canSubmit ? 1 : 0.6)

                        Text(!isRegister && loginMethod == .emailCode
                             ? "需先在「个人 → 账号安全」绑定邮箱后方可使用验证码登录。"
                             : "登录后多端自动同步门店数据；店长可创建只读员工账号。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .stroke(Color.primary.opacity(scheme == .dark ? 0.10 : 0.06), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.10), radius: 24, y: 12)

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            store.enterOfflineGuestMode()
                        }
                    } label: {
                        Text("暂不登录，离线查看本地数据")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                            .underline()
                    }
                    .padding(.top, 4)

                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 22)
                .frame(maxWidth: 420)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(isPresented: $showForgotSheet) {
            ForgotPasswordSheet(initialEmail: email)
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
        }
    }

    private func startCooldown() {
        sendCooldown = 60
        Task {
            while sendCooldown > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if sendCooldown > 0 { sendCooldown -= 1 }
            }
        }
    }

    private func sendLoginCode() {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        errorMessage = ""
        sendingCode = true
        let apiUrl = store.cloudConfig.trimmedApiUrl
        Task {
            let res = await store.cloudSendEmailCode(email: trimmed, purpose: "login", apiUrlOverride: apiUrl)
            sendingCode = false
            if res.ok {
                startCooldown()
                store.showToast(res.message)
            } else {
                errorMessage = res.message
            }
        }
    }

    private func submit() {
        errorMessage = ""
        submitting = true
        let apiUrl = store.cloudConfig.trimmedApiUrl
        if !isRegister && loginMethod == .emailCode {
            let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedCode = emailCode.trimmingCharacters(in: .whitespacesAndNewlines)
            Task {
                let res = await store.cloudLoginByEmailCode(apiUrl: apiUrl, email: trimmedEmail, code: trimmedCode)
                submitting = false
                if !res.ok {
                    errorMessage = res.message
                }
            }
            return
        }
        Task { @MainActor in
            let res: (ok: Bool, message: String)
            if isRegister {
                res = await store.cloudRegisterOwner(
                    apiUrl: apiUrl,
                    storeName: storeName,
                    username: username,
                    password: password,
                    displayName: displayName.isEmpty ? "店长" : displayName
                )
            } else {
                res = await store.cloudLogin(
                    apiUrl: apiUrl,
                    username: username,
                    password: password
                )
            }
            submitting = false
            if !res.ok {
                errorMessage = res.message
            }
        }
    }
}

private struct ForgotPasswordSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var email: String
    @State private var code = ""
    @State private var newPassword = ""
    @State private var sendCooldown = 0
    @State private var sendingCode = false
    @State private var submitting = false
    @State private var errorMsg = ""

    init(initialEmail: String = "") {
        _email = State(initialValue: initialEmail)
    }

    private var canSubmit: Bool {
        !submitting
            && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && code.trimmingCharacters(in: .whitespacesAndNewlines).count >= 4
            && newPassword.count >= 6
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("通过已绑定邮箱重置密码") {
                    TextField("已绑定邮箱（163/QQ 等）", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.emailAddress)

                    HStack {
                        TextField("6 位验证码", text: $code)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                        Button(sendCooldown > 0 ? "\(sendCooldown)s" : (sendingCode ? "发送中" : "发送验证码")) {
                            sendCode()
                        }
                        .font(.caption.weight(.semibold))
                        .disabled(sendingCode || sendCooldown > 0 || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    SecureField("新密码（至少 6 位）", text: $newPassword)
                        .textContentType(.newPassword)
                }
                .glassSheetRowBackground()

                if !errorMsg.isEmpty {
                    Section {
                        Text(errorMsg)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    .glassSheetRowBackground()
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("找回密码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("重置密码") {
                        submit()
                    }
                    .disabled(!canSubmit)
                }
            }
        }
    }

    private func startCooldown() {
        sendCooldown = 60
        Task {
            while sendCooldown > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if sendCooldown > 0 { sendCooldown -= 1 }
            }
        }
    }

    private func sendCode() {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        errorMsg = ""
        sendingCode = true
        let apiUrl = store.cloudConfig.trimmedApiUrl
        Task {
            let res = await store.cloudSendEmailCode(email: trimmed, purpose: "reset", apiUrlOverride: apiUrl)
            sendingCode = false
            if res.ok {
                startCooldown()
                store.showToast(res.message)
            } else {
                errorMsg = res.message
            }
        }
    }

    private func submit() {
        errorMsg = ""
        submitting = true
        let apiUrl = store.cloudConfig.trimmedApiUrl
        Task {
            let res = await store.cloudResetPasswordByEmail(
                email: email,
                code: code,
                newPassword: newPassword,
                apiUrlOverride: apiUrl
            )
            submitting = false
            if res.ok {
                store.showToast(res.message)
                dismiss()
            } else {
                errorMsg = res.message
            }
        }
    }
}

