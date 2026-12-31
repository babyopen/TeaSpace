import SwiftUI

// MARK: - 主题色板与设计令牌（严格遵循 Apple HIG 语义色与 Liquid Glass 分层规范）

enum AppTheme {
    static var customAccentHex: String = "" {
        didSet {
            if oldValue != customAccentHex {
                cachedBrandLight = nil
                cachedBrandDark = nil
                cachedOnBrandLight = nil
                cachedOnBrandDark = nil
            }
        }
    }

    private static var cachedBrandLight: Color?
    private static var cachedBrandDark: Color?
    private static var cachedOnBrandLight: Color?
    private static var cachedOnBrandDark: Color?

    static func sanitizeHex(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard trimmed.count == 7, trimmed.hasPrefix("#") else { return "" }
        let hexPart = trimmed.dropFirst()
        guard hexPart.allSatisfy({ $0.isHexDigit }) else { return "" }
        return trimmed
    }

    static func brand(for scheme: ColorScheme) -> Color {
        if scheme == .dark, let cached = cachedBrandDark { return cached }
        if scheme != .dark, let cached = cachedBrandLight { return cached }
        let clean = sanitizeHex(customAccentHex)
        let resolved: Color
        if !clean.isEmpty, let custom = Color(hex: clean, scheme: scheme) {
            resolved = custom
        } else {
            resolved = scheme == .dark
                ? Color(red: 0.039, green: 0.518, blue: 1.000) // #0A84FF
                : Color(red: 0.000, green: 0.478, blue: 1.000) // #007AFF
        }
        if scheme == .dark {
            cachedBrandDark = resolved
        } else {
            cachedBrandLight = resolved
        }
        return resolved
    }

    static func onBrand(for scheme: ColorScheme) -> Color {
        if scheme == .dark, let cached = cachedOnBrandDark { return cached }
        if scheme != .dark, let cached = cachedOnBrandLight { return cached }
        let color = brand(for: scheme)
        let resolved = color.relativeLuminance > 0.48 ? Color(red: 0.118, green: 0.090, blue: 0.075) : .white
        if scheme == .dark {
            cachedOnBrandDark = resolved
        } else {
            cachedOnBrandLight = resolved
        }
        return resolved
    }

    static func canvasBase(for scheme: ColorScheme) -> Color {
        Color(.systemGroupedBackground)
    }

    static func surfaceCard(for scheme: ColorScheme) -> Color {
        Color(.secondarySystemGroupedBackground)
    }

    static func statusDanger(for scheme: ColorScheme) -> Color {
        Color(.systemRed)
    }

    static func statusWarning(for scheme: ColorScheme) -> Color {
        Color(.systemOrange)
    }

    static func statusSuccess(for scheme: ColorScheme) -> Color {
        Color(.systemGreen)
    }
}

extension Color {
    var relativeLuminance: Double {
        let uiColor = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) else { return 0.5 }
        func toLinear(_ c: CGFloat) -> Double {
            let s = Double(c)
            return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b)
    }

    init?(hex: String, scheme: ColorScheme = .light) {
        let clean = AppTheme.sanitizeHex(hex)
        guard !clean.isEmpty, let value = UInt64(clean.dropFirst(), radix: 16) else { return nil }
        var r = Double((value >> 16) & 0xFF) / 255.0
        var g = Double((value >> 8) & 0xFF) / 255.0
        var b = Double(value & 0xFF) / 255.0
        if scheme == .dark {
            let toLinear: (Double) -> Double = { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            let lum = 0.2126 * toLinear(r) + 0.7152 * toLinear(g) + 0.0722 * toLinear(b)
            let mix = lum < 0.08 ? 0.34 : 0.16
            r = r + (1.0 - r) * mix
            g = g + (1.0 - g) * mix
            b = b + (1.0 - b) * mix
        }
        self.init(red: r, green: g, blue: b)
    }

    var toHexString: String {
        let uiColor = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) else { return "" }
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }
}

// MARK: - 系统语义背景（有自定义照片时自动叠加可读性遮罩）

struct AmbientBackgroundView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: ShopStore

    var body: some View {
        AppTheme.canvasBase(for: scheme)
            .overlay {
                if let uiImage = store.customBgImage {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                }
            }
            .overlay {
                if store.customBgImage != nil {
                    if scheme == .dark {
                        Color.black.opacity(store.customBgIsBright ? 0.42 : 0.30)
                    } else {
                        Color.white.opacity(store.customBgIsBright ? 0.22 : 0.28)
                    }
                }
            }
            .clipped()
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

// MARK: - HIG + Liquid Glass 分层修饰器（玻璃仅用于控件层）

struct GlassControlGroup<Content: View>: View {
    let spacing: CGFloat?
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

struct GlassControlModifier<S: Shape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let shape: S
    let interactive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            let strokeColor: Color = contrast == .increased
                ? Color(.separator)
                : Color.primary.opacity(scheme == .dark ? 0.14 : 0.08)
            let strokeWidth: CGFloat = contrast == .increased ? 1 : 0.5
            content
                .background(Color(.secondarySystemGroupedBackground), in: shape)
                .overlay(
                    shape.stroke(strokeColor, lineWidth: strokeWidth)
                )
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(
                    interactive ? .regular.interactive() : .regular,
                    in: shape
                )
            } else {
                fallbackGlass(content)
            }
            #else
            fallbackGlass(content)
            #endif
        }
    }

    private func fallbackGlass(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 3)
    }
}

struct SoftActionPillModifier<S: Shape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let tint: Color?
    let shape: S

    func body(content: Content) -> some View {
        if let tint {
            content
                .background(tint.opacity(scheme == .dark ? 0.22 : 0.12), in: shape)
        } else {
            content
                .background(Color(.tertiarySystemFill), in: shape)
        }
    }
}

struct FilterChipModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let selected: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if selected {
            content
                .foregroundStyle(AppTheme.onBrand(for: scheme))
                .background(AppTheme.brand(for: scheme), in: Capsule())
        } else if reduceTransparency || contrast == .increased {
            content
                .foregroundStyle(.primary)
                .background(Color(.tertiarySystemFill), in: Capsule())
                .overlay {
                    if contrast == .increased {
                        Capsule().strokeBorder(Color(.separator), lineWidth: 0.75)
                    }
                }
        } else {
            // 列表内联筛选胶囊使用轻量填充 + 细描边，避免转场/滚动时批量创建实时玻璃采样面
            fallbackPill(content)
        }
    }

    private func fallbackPill(_ content: Content) -> some View {
        content
            .foregroundStyle(.primary)
            .background(
                scheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.72),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    scheme == .dark ? Color.white.opacity(0.18) : Color.white.opacity(0.55),
                    lineWidth: 0.5
                )
            )
    }
}

struct ConditionalGlassPill: ViewModifier {
    let enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.glassControl(in: Capsule(), interactive: true)
        } else {
            content
        }
    }
}

extension View {
    func glassControl<S: Shape>(in shape: S = Capsule(), interactive: Bool = false) -> some View {
        modifier(GlassControlModifier(shape: shape, interactive: interactive))
    }

    func softActionPill<S: Shape>(tint: Color? = nil, in shape: S = Capsule()) -> some View {
        modifier(SoftActionPillModifier(tint: tint, shape: shape))
    }

    func conditionalGlassPill(_ enabled: Bool) -> some View {
        modifier(ConditionalGlassPill(enabled: enabled))
    }

    func filterChip(selected: Bool) -> some View {
        modifier(FilterChipModifier(selected: selected))
    }

    func customBackgroundIfNeeded(_ hasCustomBg: Bool) -> some View {
        self
            .scrollContentBackground(hasCustomBg ? .hidden : .visible)
            .background {
                if hasCustomBg {
                    AmbientBackgroundView()
                }
            }
    }

    func adaptiveRowBackground(_ hasCustomBg: Bool) -> some View {
        listRowBackground(AdaptiveRowBackground(hasCustomBg: hasCustomBg))
    }

    func adaptiveRowBackground(_ hasCustomBg: Bool, storedCardOpacity: Double) -> some View {
        listRowBackground(ResolvedRowBackground(hasCustomBg: hasCustomBg, storedCardOpacity: storedCardOpacity))
    }
}

enum AppRadius {
    static let sm: CGFloat = 8
    static let md: CGFloat = 10
    static let lg: CGFloat = 12
    static let card: CGFloat = 14
    static let sheet: CGFloat = 22
}

enum AppMotion {
    static func spring(response: Double = 0.28, dampingFraction: Double = 0.85, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: response, dampingFraction: dampingFraction)
    }
}

extension AppTheme {
    static let cardOpacityStorageKey = "nc_custom_bg_card_opacity"

    static func resolvedCardOpacity(stored: Double, scheme: ColorScheme) -> Double {
        if stored >= 0.40 && stored <= 0.96 {
            return stored
        }
        return scheme == .dark ? 0.76 : 0.80
    }
}

struct UnifiedCardBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(AppTheme.cardOpacityStorageKey) private var storedCardOpacity: Double = 0
    let hasCustomBg: Bool
    var cornerRadius: CGFloat = 22

    var body: some View {
        if hasCustomBg && !reduceTransparency && contrast != .increased {
            // 自定义背景滚动列表使用轻量半透着色层，避免逐行离屏高斯模糊导致掉帧
            let opacity = AppTheme.resolvedCardOpacity(stored: storedCardOpacity, scheme: scheme)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(scheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.12).opacity(opacity) : Color.white.opacity(opacity))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(scheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55), lineWidth: 0.5)
                )
        } else {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(AppTheme.surfaceCard(for: scheme))
                .overlay(
                    Group {
                        if contrast == .increased {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(Color(.separator), lineWidth: 0.75)
                        }
                    }
                )
        }
    }
}

struct SoftCardDivider: View {
    @Environment(\.colorScheme) private var scheme
    var leading: CGFloat = 16
    var trailing: CGFloat = 16

    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(scheme == .dark ? 0.08 : 0.055))
            .frame(height: 0.5)
            .padding(.leading, leading)
            .padding(.trailing, trailing)
    }
}

struct AdaptiveRowBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(AppTheme.cardOpacityStorageKey) private var storedCardOpacity: Double = 0
    let hasCustomBg: Bool

    var body: some View {
        ResolvedRowBackground(hasCustomBg: hasCustomBg, storedCardOpacity: storedCardOpacity)
    }
}

/// 轻量行背景视图：不持有 @AppStorage，避免列表逐行订阅 UserDefaults 变更
struct ResolvedRowBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let hasCustomBg: Bool
    let storedCardOpacity: Double

    var body: some View {
        if hasCustomBg && !reduceTransparency && contrast != .increased {
            // 避免 List 每行独立 .ultraThinMaterial 模糊通道拖慢滚动帧率
            let opacity = AppTheme.resolvedCardOpacity(stored: storedCardOpacity, scheme: scheme)
            Rectangle()
                .fill(scheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.12).opacity(opacity) : Color.white.opacity(opacity))
        } else {
            AppTheme.surfaceCard(for: scheme)
        }
    }
}

// MARK: - 通用徽章

struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
    }
}


enum InsetSheetLayout {
    static let separatorInset: CGFloat = 16
    static let sectionSpacing: CGFloat = 16
    static let cardBackground = Color(.secondarySystemGroupedBackground)
    static let sheetBackground = Color(.systemGroupedBackground)
}

extension View {
    func glassSheetStyle() -> some View {
        self
            .presentationDragIndicator(.visible)
            .presentationBackground(InsetSheetLayout.sheetBackground)
    }

    func glassSheetRowBackground() -> some View {
        insetGroupedRow()
    }

    func insetGroupedSheetList() -> some View {
        self
            .listStyle(.insetGrouped)
            .listSectionSpacing(InsetSheetLayout.sectionSpacing)
            .scrollContentBackground(.hidden)
    }
}

struct GlassSheetRowBackground: View {
    var body: some View {
        Rectangle()
            .fill(InsetSheetLayout.cardBackground)
    }
}

// MARK: - 通用二级 / 三级页面与弹出 Sheet 容器及行组件（抽自 CategoryManagerSheet 样板）

extension View {
    /// 左右对称缩进分隔线，两端与行内容对齐，不顶到分组卡片边缘
    func insetCardSeparators(leading: CGFloat = InsetSheetLayout.separatorInset, trailing: CGFloat = InsetSheetLayout.separatorInset) -> some View {
        self
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + leading }
            .alignmentGuide(.listRowSeparatorTrailing) { $0[.trailing] - trailing }
    }

    /// 统一二级/三级列表行样式（系统语义卡片底色 + 左右缩进分隔线，兼容深浅色）
    func insetGroupedRow() -> some View {
        self
            .listRowBackground(GlassSheetRowBackground())
            .insetCardSeparators()
    }
}

/// 统一弹出 Sheet 骨架：NavigationStack + insetGrouped List + 居中标题 + 顶部拖拽条 + 右上角「完成」+ 可拖拽高度 + 未保存防误关
struct InsetSheetContainer<Content: View, LeadingToolbar: View, DestinationModifier: ViewModifier>: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    var doneTitle: String = "完成"
    var detents: Set<PresentationDetent> = [.medium, .large]
    var initialDetent: PresentationDetent = .medium
    var isDirty: Bool = false
    var onDone: (() -> Void)? = nil
    var onDiscard: (() -> Void)? = nil
    let destinationModifier: DestinationModifier
    @ViewBuilder var leadingToolbar: () -> LeadingToolbar
    @ViewBuilder var content: () -> Content

    @State private var selectedDetent: PresentationDetent
    @State private var showDiscardConfirm = false

    init(
        title: String,
        doneTitle: String = "完成",
        detents: Set<PresentationDetent> = [.medium, .large],
        initialDetent: PresentationDetent = .medium,
        isDirty: Bool = false,
        onDone: (() -> Void)? = nil,
        onDiscard: (() -> Void)? = nil,
        destinationModifier: DestinationModifier,
        @ViewBuilder leadingToolbar: @escaping () -> LeadingToolbar,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.doneTitle = doneTitle
        self.detents = detents
        self.initialDetent = initialDetent
        self.isDirty = isDirty
        self.onDone = onDone
        self.onDiscard = onDiscard
        self.destinationModifier = destinationModifier
        self.leadingToolbar = leadingToolbar
        self.content = content
        _selectedDetent = State(initialValue: initialDetent)
    }

    private var activeDetents: Set<PresentationDetent> {
        // 全屏态仅保留 .large，确保下滑可直接关闭而不会先卡在半屏
        if selectedDetent == .large && detents.contains(.large) {
            return [.large]
        }
        return detents
    }

    var body: some View {
        NavigationStack {
            List {
                content()
            }
            .insetGroupedSheetList()
            .modifier(destinationModifier)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if let onDone {
                            onDone()
                        } else if isDirty {
                            showDiscardConfirm = true
                        } else {
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("返回")
                }
                ToolbarItem(placement: .confirmationAction) {
                    leadingToolbar()
                }
            }
            .confirmationDialog(
                "放弃未保存的修改？",
                isPresented: $showDiscardConfirm,
                titleVisibility: .visible
            ) {
                Button("放弃修改", role: .destructive) {
                    onDiscard?()
                    dismiss()
                }
                Button("继续编辑", role: .cancel) {}
            }
        }
        .presentationDetents(activeDetents, selection: $selectedDetent)
        .interactiveDismissDisabled(isDirty)
        .glassSheetStyle()
    }
}

struct NoSheetDestinationModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
    }
}

extension InsetSheetContainer where DestinationModifier == NoSheetDestinationModifier {
    init(
        title: String,
        doneTitle: String = "完成",
        detents: Set<PresentationDetent> = [.medium, .large],
        initialDetent: PresentationDetent = .medium,
        isDirty: Bool = false,
        onDone: (() -> Void)? = nil,
        onDiscard: (() -> Void)? = nil,
        @ViewBuilder leadingToolbar: @escaping () -> LeadingToolbar,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            title: title,
            doneTitle: doneTitle,
            detents: detents,
            initialDetent: initialDetent,
            isDirty: isDirty,
            onDone: onDone,
            onDiscard: onDiscard,
            destinationModifier: NoSheetDestinationModifier(),
            leadingToolbar: leadingToolbar,
            content: content
        )
    }
}

extension InsetSheetContainer where LeadingToolbar == EmptyView, DestinationModifier == NoSheetDestinationModifier {
    init(
        title: String,
        doneTitle: String = "完成",
        detents: Set<PresentationDetent> = [.medium, .large],
        initialDetent: PresentationDetent = .medium,
        isDirty: Bool = false,
        onDone: (() -> Void)? = nil,
        onDiscard: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            title: title,
            doneTitle: doneTitle,
            detents: detents,
            initialDetent: initialDetent,
            isDirty: isDirty,
            onDone: onDone,
            onDiscard: onDiscard,
            destinationModifier: NoSheetDestinationModifier(),
            leadingToolbar: { EmptyView() },
            content: content
        )
    }
}

extension InsetSheetContainer where LeadingToolbar == EmptyView {
    init(
        title: String,
        doneTitle: String = "完成",
        detents: Set<PresentationDetent> = [.medium, .large],
        initialDetent: PresentationDetent = .medium,
        isDirty: Bool = false,
        onDone: (() -> Void)? = nil,
        onDiscard: (() -> Void)? = nil,
        destinationModifier: DestinationModifier,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            title: title,
            doneTitle: doneTitle,
            detents: detents,
            initialDetent: initialDetent,
            isDirty: isDirty,
            onDone: onDone,
            onDiscard: onDiscard,
            destinationModifier: destinationModifier,
            leadingToolbar: { EmptyView() },
            content: content
        )
    }
}

/// 单独成卡片的说明文字区块（样式对齐样板页顶部提示卡）
struct InsetNoticeSection: View {
    let text: String
    var systemImage: String = "info.circle"

    var body: some View {
        Section {
            Label(text, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .insetGroupedRow()
    }
}

/// 通用行内输入框区块（单独成卡片，对齐样板页「新增分类」卡片）
struct InsetInputSection: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    var actionTitle: String
    var actionDisabled: Bool = false
    let onSubmit: () -> Void

    var body: some View {
        Section(title) {
            HStack {
                TextField(placeholder, text: $text)
                Button(actionTitle, action: onSubmit)
                    .disabled(actionDisabled)
            }
        }
        .insetGroupedRow()
    }
}
