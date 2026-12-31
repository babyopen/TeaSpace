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

    static func surfaceTertiary(for scheme: ColorScheme) -> Color {
        Color(.tertiarySystemGroupedBackground)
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

// MARK: - Base64 图片解码与内存缓存（避免主线程反复解码导致掉帧）

enum Base64ImageHelper {
    private static let cache = NSCache<NSString, UIImage>()

    static func decode(_ raw: String) -> UIImage? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let key = trimmed as NSString
        if let hit = cache.object(forKey: key) {
            return hit
        }
        let base64String: String
        if let comma = trimmed.firstIndex(of: ","), trimmed.hasPrefix("data:image") {
            base64String = String(trimmed[trimmed.index(after: comma)...])
        } else {
            base64String = trimmed
        }
        guard let data = Data(base64Encoded: base64String),
              let image = UIImage(data: data) else {
            return nil
        }
        cache.setObject(image, forKey: key)
        return image
    }

    static func decodeAsync(_ raw: String) async -> UIImage? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let hit = cache.object(forKey: trimmed as NSString) {
            return hit
        }
        return await Task.detached(priority: .userInitiated) {
            decode(trimmed)
        }.value
    }

    static func averageLuminance(_ image: UIImage) -> Double {
        let size = CGSize(width: 16, height: 16)
        let bytesPerRow = 16 * 4
        var buffer = [UInt8](repeating: 0, count: 16 * 16 * 4)
        guard let ctx = CGContext(
            data: &buffer,
            width: 16,
            height: 16,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = image.cgImage else {
            return 0.5
        }
        ctx.draw(cgImage, in: CGRect(origin: .zero, size: size))
        var sum = 0.0
        for i in stride(from: 0, to: buffer.count, by: 4) {
            sum += (0.2126 * Double(buffer[i]) + 0.7152 * Double(buffer[i + 1]) + 0.0722 * Double(buffer[i + 2])) / 255.0
        }
        return sum / 256.0
    }

    static func topRegionLuminance(_ image: UIImage) -> Double {
        guard let cgImage = image.cgImage else { return averageLuminance(image) }
        let stripHeight = max(1, Int(Double(cgImage.height) * 0.16))
        let cropRect = CGRect(x: 0, y: 0, width: cgImage.width, height: stripHeight)
        guard let topCg = cgImage.cropping(to: cropRect) else { return averageLuminance(image) }
        let size = CGSize(width: 16, height: 8)
        let bytesPerRow = 16 * 4
        var buffer = [UInt8](repeating: 0, count: 16 * 8 * 4)
        guard let ctx = CGContext(
            data: &buffer,
            width: 16,
            height: 8,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return averageLuminance(image)
        }
        ctx.draw(topCg, in: CGRect(origin: .zero, size: size))
        var sum = 0.0
        for i in stride(from: 0, to: buffer.count, by: 4) {
            sum += (0.2126 * Double(buffer[i]) + 0.7152 * Double(buffer[i + 1]) + 0.0722 * Double(buffer[i + 2])) / 255.0
        }
        return sum / 128.0
    }

    static func compressToDataURL(_ imageData: Data, maxSide: CGFloat, quality: CGFloat) -> String? {
        guard let uiImage = UIImage(data: imageData) else { return nil }
        let maxDim = max(uiImage.size.width, uiImage.size.height)
        guard maxDim > 0 else { return nil }
        let scale = min(1.0, maxSide / maxDim)
        let newSize = CGSize(width: uiImage.size.width * scale, height: uiImage.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        let resized = renderer.image { _ in
            uiImage.draw(in: CGRect(origin: .zero, size: newSize))
        }
        guard let jpeg = resized.jpegData(compressionQuality: quality) else { return nil }
        return "data:image/jpeg;base64," + jpeg.base64EncodedString()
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

struct ContentCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var cornerRadius: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AppTheme.surfaceCard(for: scheme))
            )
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
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content
                    .foregroundStyle(.primary)
                    .glassEffect(.regular.interactive(), in: Capsule())
            } else {
                fallbackPill(content)
            }
            #else
            fallbackPill(content)
            #endif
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

    func contentCard(cornerRadius: CGFloat = 16) -> some View {
        modifier(ContentCardModifier(cornerRadius: cornerRadius))
    }

    func filterChip(selected: Bool) -> some View {
        modifier(FilterChipModifier(selected: selected))
    }

    func customBackgroundIfNeeded(_ hasCustomBg: Bool) -> some View {
        self
            .scrollContentBackground(hasCustomBg ? .hidden : .visible)
            .background { AmbientBackgroundView() }
    }

    func adaptiveRowBackground(_ hasCustomBg: Bool) -> some View {
        listRowBackground(AdaptiveRowBackground(hasCustomBg: hasCustomBg))
    }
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

struct AdaptiveSectionHeader: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    let hasCustomBg: Bool

    var body: some View {
        if hasCustomBg {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.primary.opacity(0.88))
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(
                    scheme == .dark ? Color.black.opacity(0.38) : Color.white.opacity(0.68),
                    in: Capsule()
                )
        } else {
            Text(title)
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
        self
            .listRowBackground(GlassSheetRowBackground())
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + InsetSheetLayout.separatorInset }
            .alignmentGuide(.listRowSeparatorTrailing) { $0[.trailing] - InsetSheetLayout.separatorInset }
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
