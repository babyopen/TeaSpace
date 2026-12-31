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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedTab: MainTab = .recipes
    @State private var lastMainTab: MainTab = .recipes
    @State private var visitedTabs: Set<MainTab> = [.recipes]
    @State private var dragX: CGFloat? = nil
    @State private var showPrep = false
    @State private var showAI = false
    @State private var aiDragProgress: CGFloat = 0
    @State private var containerWidth: CGFloat = 393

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
                    .modifier(ToastBackgroundModifier(isError: toast.isError))
                    .shadow(color: .black.opacity(toast.isError ? 0.16 : 0.08), radius: 10, y: 4)
                    .padding(.top, 12)
                    .allowsHitTesting(false)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .animation(AppMotion.spring(response: 0.35, dampingFraction: 0.8, reduceMotion: reduceMotion), value: store.toast)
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
                if !visitedTabs.contains(newValue) {
                    visitedTabs.insert(newValue)
                }
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                store.handleAppDidBecomeActive()
            }
        }
        .onChange(of: store.activeStoreId) { _, _ in
            recipeSearch = ""
            recipeFilter = "全部"
            inventorySearch = ""
            inventoryFilter = "全部"
            expirySearch = ""
            expiryFilter = "全部"
        }
        .alert(
            "导入离线访客数据？",
            isPresented: Binding(
                get: { store.guestImportPrompt != nil },
                set: { if !$0 { store.dismissGuestImportPrompt() } }
            )
        ) {
            Button("导入到当前门店") {
                Task { _ = await store.cloudImportGuestDataToCurrentStore() }
            }
            Button("暂不导入", role: .cancel) {
                store.dismissGuestImportPrompt()
            }
        } message: {
            if let prompt = store.guestImportPrompt {
                Text("检测到登录前的离线数据（\(prompt.summary)），尚未自动合并。是否导入到「\(prompt.storeName)」？导入按条目去重，配方/SOP 将作为本店自建数据。")
            }
        }
    }

    private func openAI() {
        aiDragProgress = 0
        withAnimation(AppMotion.spring(response: 0.30, dampingFraction: 0.88, reduceMotion: reduceMotion)) {
            showAI = true
        }
    }

    private func returnFromAI() {
        withAnimation(AppMotion.spring(response: 0.28, dampingFraction: 0.90, reduceMotion: reduceMotion)) {
            showAI = false
            aiDragProgress = 0
            selectedTab = lastMainTab
        }
    }

    private func finishSwipeReturnFromAI() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            showAI = false
            aiDragProgress = 0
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
        let tabSelection = Binding<MainTab>(
            get: { selectedTab == .ai ? lastMainTab : selectedTab },
            set: { newValue in
                if newValue == .ai {
                    openAI()
                } else {
                    selectedTab = newValue
                    lastMainTab = newValue
                    if !visitedTabs.contains(newValue) {
                        visitedTabs.insert(newValue)
                    }
                }
            }
        )
        let parallaxOffset = reduceMotion ? 0 : max(0, (1 - aiDragProgress) * containerWidth * 0.24)

        return ZStack {
            TabView(selection: tabSelection) {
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

                Tab(value: MainTab.ai, role: aiTabRole) {
                    Color.clear
                } label: {
                    Label(MainTab.ai.title, systemImage: MainTab.ai.systemImage)
                }
            }
            .tint(AppTheme.brand(for: scheme))
            .tabBarMinimizeBehavior(.never)
            .offset(x: showAI ? -parallaxOffset : 0)
            .allowsHitTesting(!showAI)
            .accessibilityHidden(showAI)

            if showAI {
                Color.black
                    .opacity(0.24 * (1 - aiDragProgress))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .zIndex(9)

                AIAssistantView(
                    returnTab: lastMainTab,
                    swipeProgress: $aiDragProgress,
                    onSwipeReturn: finishSwipeReturnFromAI,
                    onReturn: returnFromAI
                )
                .transition(reduceMotion ? .opacity : .move(edge: .trailing))
                .zIndex(10)
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if newWidth > 0 { containerWidth = newWidth }
        }
    }

    @available(iOS 26.0, *)
    private var aiTabRole: TabRole {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            return .prominent
        }
        #endif
        return .search
    }
    #endif

    // MARK: - iOS 17–25 回退：原生材质悬浮胶囊导航栏

    private var legacyFloatingTabContainer: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                if visitedTabs.contains(.recipes) || selectedTab == .recipes {
                    RecipesView(showPrep: $showPrep, searchText: $recipeSearch, selectedFilter: $recipeFilter)
                        .opacity(selectedTab == .recipes ? 1 : 0)
                        .allowsHitTesting(selectedTab == .recipes)
                        .accessibilityHidden(selectedTab != .recipes)
                        .zIndex(selectedTab == .recipes ? 1 : 0)
                }
                if visitedTabs.contains(.inventory) || selectedTab == .inventory {
                    InventoryView(searchText: $inventorySearch, selectedFilter: $inventoryFilter)
                        .opacity(selectedTab == .inventory ? 1 : 0)
                        .allowsHitTesting(selectedTab == .inventory)
                        .accessibilityHidden(selectedTab != .inventory)
                        .zIndex(selectedTab == .inventory ? 1 : 0)
                }
                if visitedTabs.contains(.expiry) || selectedTab == .expiry {
                    ExpiryView(searchText: $expirySearch, selectedFilter: $expiryFilter)
                        .opacity(selectedTab == .expiry ? 1 : 0)
                        .allowsHitTesting(selectedTab == .expiry)
                        .accessibilityHidden(selectedTab != .expiry)
                        .zIndex(selectedTab == .expiry ? 1 : 0)
                }
                if visitedTabs.contains(.profile) || selectedTab == .profile {
                    ProfileView()
                        .opacity(selectedTab == .profile ? 1 : 0)
                        .allowsHitTesting(selectedTab == .profile)
                        .accessibilityHidden(selectedTab != .profile)
                        .zIndex(selectedTab == .profile ? 1 : 0)
                }
            }
            .offset(x: showAI && !reduceMotion ? -max(0, (1 - aiDragProgress) * containerWidth * 0.24) : 0)
            .allowsHitTesting(!showAI)
            .accessibilityHidden(showAI)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !showAI {
                HStack(spacing: 12) {
                    SlidingGlassTabBar(
                        selectedTab: $selectedTab,
                        dragX: $dragX,
                        badgeForTab: badgeCount(for:)
                    )

                    Button {
                        openAI()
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
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }

            if showAI {
                Color.black
                    .opacity(0.24 * (1 - aiDragProgress))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .zIndex(9)

                AIAssistantView(
                    returnTab: lastMainTab,
                    swipeProgress: $aiDragProgress,
                    onSwipeReturn: finishSwipeReturnFromAI,
                    onReturn: returnFromAI
                )
                .transition(reduceMotion ? .opacity : .move(edge: .trailing))
                .zIndex(10)
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if newWidth > 0 { containerWidth = newWidth }
        }
        .animation(AppMotion.spring(response: 0.30, dampingFraction: 0.84, reduceMotion: reduceMotion), value: showAI)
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

private struct ToastBackgroundModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let isError: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isError {
            content.background(AppTheme.statusDanger(for: scheme), in: Capsule())
        } else {
            content.glassControl(in: Capsule(), interactive: false)
        }
    }
}

private struct SlidingGlassTabBar: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                    .animation(dragX == nil ? AppMotion.spring(response: 0.26, dampingFraction: 0.82, reduceMotion: reduceMotion) : nil, value: selectedTab)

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
                        withAnimation(AppMotion.spring(response: 0.26, dampingFraction: 0.82, reduceMotion: reduceMotion)) {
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
    @State private var showPassword = false
    @State private var email = ""
    @State private var emailCode = ""
    @State private var showForgotSheet = false
    @State private var errorMessage = ""
    @State private var submitting = false

    private var brandColor: Color {
        AppTheme.brand(for: scheme)
    }

    private var canSubmit: Bool {
        if submitting { return false }
        if isRegister {
            return !storeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && password.count >= 8 // 注册新密码至少 8 位，与服务端一致
        }
        if loginMethod == .emailCode {
            return !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && emailCode.count == 6
        }
        return !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && password.count >= 6
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 24) {
                    Spacer(minLength: 40)

                    // 品牌标识
                    VStack(spacing: 12) {
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 68, height: 68)
                            .background(
                                brandColor.gradient,
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                            )
                            .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.14), radius: 12, y: 6)

                        VStack(spacing: 4) {
                            Text("Tea Space")
                                .font(.title.weight(.bold))
                                .foregroundStyle(.primary)

                            Text(isRegister ? "创建新门店并开启云同步" : "门店云同步")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    // 单一顶层模式切换（避免双层分段控件堆叠）
                    Picker("模式", selection: $isRegister) {
                        Text("登录").tag(false)
                        Text("创建门店").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: isRegister) { _, reg in
                        errorMessage = ""
                        if !reg {
                            if username.isEmpty && !store.lastCloudUsername.isEmpty {
                                username = store.lastCloudUsername
                            }
                            if email.isEmpty && !store.lastCloudEmail.isEmpty {
                                email = store.lastCloudEmail
                            }
                        }
                    }

                    // 错误提示
                    if !errorMessage.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.subheadline)
                            Text(errorMessage)
                                .font(.footnote.weight(.medium))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .foregroundStyle(AppTheme.statusDanger(for: scheme))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            AppTheme.statusDanger(for: scheme).opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }

                    // 原生 iOS 分组实底表单卡片（静态内容层保持实底，遵守 Liquid Glass 分层规范）
                    VStack(spacing: 0) {
                        if isRegister {
                            formRow(icon: "storefront") {
                                TextField("门店名称", text: $storeName)
                                    .textInputAutocapitalization(.never)
                                    .submitLabel(.next)
                            }
                            rowDivider
                            formRow(icon: "person.crop.circle") {
                                TextField("店长昵称（可选）", text: $displayName)
                                    .submitLabel(.next)
                            }
                            rowDivider
                        }

                        if !isRegister && loginMethod == .emailCode {
                            formRow(icon: "envelope") {
                                TextField("已绑定邮箱（163 / QQ）", text: $email)
                                    .keyboardType(.emailAddress)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textContentType(.emailAddress)
                                    .submitLabel(.next)
                            }
                            rowDivider
                            formRow(icon: "number") {
                                TextField("6 位验证码", text: $emailCode)
                                    .keyboardType(.numberPad)
                                    .textContentType(.oneTimeCode)
                                    .onChange(of: emailCode) { _, newValue in
                                        let filtered = String(newValue.filter(\.isNumber).prefix(6))
                                        if filtered != newValue { emailCode = filtered }
                                    }
                                SendEmailCodeButton(
                                    email: email,
                                    purpose: "login",
                                    apiUrlOverride: store.cloudConfig.trimmedApiUrl,
                                    errorMessage: $errorMessage
                                )
                                .foregroundStyle(brandColor)
                            }
                        } else {
                            formRow(icon: "person") {
                                TextField("账号", text: $username)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textContentType(.username)
                                    .submitLabel(.next)
                            }
                            rowDivider
                            formRow(icon: "lock") {
                                Group {
                                    if showPassword {
                                        TextField(isRegister ? "密码（至少 8 位）" : "密码", text: $password)
                                    } else {
                                        SecureField(isRegister ? "密码（至少 8 位）" : "密码", text: $password)
                                    }
                                }
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .textContentType(isRegister ? .newPassword : .password)
                                .submitLabel(.go)
                                .onSubmit {
                                    if canSubmit { submit() }
                                }

                                Button {
                                    showPassword.toggle()
                                } label: {
                                    Image(systemName: showPassword ? "eye.slash" : "eye")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(showPassword ? "隐藏密码" : "显示密码")
                            }
                        }
                    }
                    .background(
                        Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.primary.opacity(scheme == .dark ? 0.08 : 0.04), lineWidth: 0.5)
                    )

                    // 辅操作行（简洁无下划线）
                    if !isRegister {
                        HStack {
                            Button {
                                errorMessage = ""
                                withAnimation(.snappy(duration: 0.25)) {
                                    loginMethod = (loginMethod == .password) ? .emailCode : .password
                                }
                            } label: {
                                Text(loginMethod == .password ? "改用邮箱验证码" : "改用密码登录")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(brandColor)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button {
                                showForgotSheet = true
                            } label: {
                                Text("忘记密码？")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 4)
                        .padding(.top, -10)
                    } else if !password.isEmpty && password.count < 8 {
                        Text("密码至少需要 8 位")
                            .font(.caption)
                            .foregroundStyle(AppTheme.statusDanger(for: scheme))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                            .padding(.top, -14)
                    }

                    // 主操作按钮
                    Button {
                        submit()
                    } label: {
                        HStack(spacing: 8) {
                            if submitting {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(isRegister ? "创建门店" : "登录")
                                .font(.body.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(brandColor, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)
                    .opacity(canSubmit ? 1 : 0.45)
                    .padding(.top, 2)

                    Text(footerHint)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                        .padding(.top, -8)

                    Spacer(minLength: 36)

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            store.enterOfflineGuestMode()
                        }
                    } label: {
                        Text("先离线查看本地数据")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 12)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 420)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(.snappy(duration: 0.24), value: isRegister)
        .onAppear {
            if username.isEmpty && !store.lastCloudUsername.isEmpty {
                username = store.lastCloudUsername
            }
            if email.isEmpty && !store.lastCloudEmail.isEmpty {
                email = store.lastCloudEmail
            }
        }
        .sheet(isPresented: $showForgotSheet) {
            ForgotPasswordSheet(initialEmail: email)
                .glassSheetStyle()
                .tint(brandColor)
        }
    }

    private var footerHint: String {
        if isRegister {
            return "创建后你即为店长，可在「个人 → 账号安全」绑定邮箱或添加只读员工账号。"
        }
        if loginMethod == .emailCode {
            return "需先在「个人 → 账号安全」绑定邮箱后方可使用验证码登录。"
        }
        return "登录后多端自动同步门店数据；店长可创建只读员工账号。"
    }

    private var rowDivider: some View {
        Divider()
            .padding(.leading, 48)
    }

    private func formRow<Content: View>(icon: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 22, alignment: .center)
            content()
                .font(.body)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 52)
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
    @State private var submitting = false
    @State private var errorMsg = ""

    init(initialEmail: String = "") {
        _email = State(initialValue: initialEmail)
    }

    private var canSubmit: Bool {
        !submitting
            && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && code.count == 6
            && newPassword.count >= 8
    }

    var body: some View {
        NavigationStack {
            List {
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
                            .onChange(of: code) { _, newValue in
                                let filtered = String(newValue.filter(\.isNumber).prefix(6))
                                if filtered != newValue { code = filtered }
                            }
                        SendEmailCodeButton(
                            email: email,
                            purpose: "reset",
                            apiUrlOverride: store.cloudConfig.trimmedApiUrl,
                            errorMessage: $errorMsg
                        )
                    }

                    SecureField("新密码（至少 8 位）", text: $newPassword)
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
            .insetGroupedSheetList()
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

struct SendEmailCodeButton: View {
    @EnvironmentObject private var store: ShopStore

    let email: String
    let purpose: String
    var apiUrlOverride: String? = nil
    var boxedStyle: Bool = false
    @Binding var errorMessage: String

    @State private var cooldown = 0
    @State private var cooldownTask: Task<Void, Never>?
    @State private var sending = false

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Button {
            sendCode()
        } label: {
            if boxedStyle {
                Text(cooldown > 0 ? "\(cooldown)s" : (sending ? "发送中" : "发送验证码"))
                    .font(.caption.weight(.semibold))
                    .frame(minWidth: 78)
                    .frame(height: 44)
                    .padding(.horizontal, 8)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                Text(cooldown > 0 ? "\(cooldown)s" : (sending ? "发送中" : "发送验证码"))
                    .font(.caption.weight(.semibold))
            }
        }
        .disabled(sending || cooldown > 0 || trimmedEmail.isEmpty)
        .onDisappear {
            cooldownTask?.cancel()
            cooldownTask = nil
        }
    }

    private func sendCode() {
        guard !trimmedEmail.isEmpty else { return }
        errorMessage = ""
        sending = true
        Task {
            let res = await store.cloudSendEmailCode(email: trimmedEmail, purpose: purpose, apiUrlOverride: apiUrlOverride)
            sending = false
            if res.ok {
                cooldownTask?.cancel()
                cooldown = 60
                cooldownTask = Task {
                    while !Task.isCancelled && cooldown > 0 {
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                        if Task.isCancelled { break }
                        if cooldown > 0 { cooldown -= 1 }
                    }
                }
                store.showToast(res.message)
            } else {
                errorMessage = res.message
            }
        }
    }
}

