import SwiftUI

/// 通用横滑筛选胶囊栏（配方 / 仓库 / 备料共用）
struct FilterBarView: View {
    let options: [String]
    @Binding var selection: String
    var verticalPadding: CGFloat = 2

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    Button {
                        selection = option
                    } label: {
                        Text(option)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .filterChip(selected: selection == option)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, verticalPadding)
        }
    }
}

/// 嵌入原生导航栏标题位（`.principal`）的常驻胶囊搜索框
struct ToolbarSearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .submitLabel(.search)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 14)
        .frame(minWidth: 120, idealWidth: 1000, maxWidth: .infinity)
        .frame(height: 44)
        .glassControl(in: Capsule(), interactive: true)
    }
}

/// 四个主页面共用的原生导航栏（搜索框占标题位，多选态切为已选计数与全选/取消）
struct SearchableBatchToolbarModifier<Leading: ToolbarContent, Trailing: ToolbarContent>: ViewModifier {
    let isBatchMode: Bool
    let selectedCount: Int
    var hiddenSelectedCount: Int = 0
    let allVisibleSelected: Bool
    let hasVisibleItems: Bool
    var isBusy: Bool = false
    let searchPrompt: String
    @Binding var searchText: String
    let onToggleSelectAll: () -> Void
    let onCancelBatch: () -> Void
    let leading: (() -> Leading)?
    @ToolbarContentBuilder let trailing: () -> Trailing

    func body(content: Content) -> some View {
        let base = content
            .navigationTitle(isBatchMode ? "已选 \(selectedCount) 项" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isBatchMode {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(allVisibleSelected && hasVisibleItems ? "取消全选" : "全选当前", action: onToggleSelectAll)
                            .disabled(!hasVisibleItems || isBusy)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("取消", action: onCancelBatch)
                            .disabled(isBusy)
                    }
                } else {
                    if let leading {
                        leading()
                    }
                    ToolbarItem(placement: .principal) {
                        ToolbarSearchField(prompt: searchPrompt, text: $searchText)
                    }
                    trailing()
                }
            }

        #if compiler(>=6.2)
        if #available(iOS 26.0, *), isBatchMode, hiddenSelectedCount > 0 {
            base.navigationSubtitle("含筛选外 \(hiddenSelectedCount) 项")
        } else {
            base
        }
        #else
        base
        #endif
    }
}

extension View {
    func searchableBatchToolbar<Leading: ToolbarContent, Trailing: ToolbarContent>(
        isBatchMode: Bool,
        selectedCount: Int,
        hiddenSelectedCount: Int = 0,
        allVisibleSelected: Bool,
        hasVisibleItems: Bool,
        isBusy: Bool = false,
        searchPrompt: String,
        searchText: Binding<String>,
        onToggleSelectAll: @escaping () -> Void,
        onCancelBatch: @escaping () -> Void,
        @ToolbarContentBuilder leading: @escaping () -> Leading,
        @ToolbarContentBuilder trailing: @escaping () -> Trailing
    ) -> some View {
        modifier(
            SearchableBatchToolbarModifier(
                isBatchMode: isBatchMode,
                selectedCount: selectedCount,
                hiddenSelectedCount: hiddenSelectedCount,
                allVisibleSelected: allVisibleSelected,
                hasVisibleItems: hasVisibleItems,
                isBusy: isBusy,
                searchPrompt: searchPrompt,
                searchText: searchText,
                onToggleSelectAll: onToggleSelectAll,
                onCancelBatch: onCancelBatch,
                leading: leading,
                trailing: trailing
            )
        )
    }

    func searchableBatchToolbar<Trailing: ToolbarContent>(
        isBatchMode: Bool,
        selectedCount: Int,
        hiddenSelectedCount: Int = 0,
        allVisibleSelected: Bool,
        hasVisibleItems: Bool,
        isBusy: Bool = false,
        searchPrompt: String,
        searchText: Binding<String>,
        onToggleSelectAll: @escaping () -> Void,
        onCancelBatch: @escaping () -> Void,
        @ToolbarContentBuilder trailing: @escaping () -> Trailing
    ) -> some View {
        modifier(
            SearchableBatchToolbarModifier<ToolbarItem<Void, EmptyView>, Trailing>(
                isBatchMode: isBatchMode,
                selectedCount: selectedCount,
                hiddenSelectedCount: hiddenSelectedCount,
                allVisibleSelected: allVisibleSelected,
                hasVisibleItems: hasVisibleItems,
                isBusy: isBusy,
                searchPrompt: searchPrompt,
                searchText: searchText,
                onToggleSelectAll: onToggleSelectAll,
                onCancelBatch: onCancelBatch,
                leading: nil,
                trailing: trailing
            )
        )
    }
}

// MARK: - 通用左边缘右滑返回手势（跟手位移 + 阻尼回弹）

struct EdgeSwipeBackModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let edgeWidth: CGFloat
    let threshold: CGFloat
    var dragProgress: Binding<CGFloat>? = nil
    let onDismiss: () -> Void

    @State private var dragOffset: CGFloat = 0
    @State private var viewWidth: CGFloat = 420
    @State private var isTrackingEdge = false
    @State private var isDismissing = false
    @State private var hapticTick = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if newWidth > 0 {
                    viewWidth = newWidth
                }
            }
            .offset(x: reduceMotion ? 0 : dragOffset)
            .shadow(color: dragOffset > 0 ? .black.opacity(0.18) : .clear, radius: 14, x: -6, y: 0)
            .simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .local)
                    .onChanged { value in
                        guard !isDismissing else { return }
                        if !isTrackingEdge {
                            guard value.startLocation.x <= edgeWidth else { return }
                            let dx = value.translation.width
                            let dy = abs(value.translation.height)
                            guard dx > 0, dx > dy * 1.15 else { return }
                            isTrackingEdge = true
                        }
                        let next = max(0, value.translation.width)
                        dragOffset = next
                        dragProgress?.wrappedValue = min(1, next / max(viewWidth, 1))
                    }
                    .onEnded { value in
                        guard isTrackingEdge, !isDismissing else { return }
                        isTrackingEdge = false
                        let dx = value.translation.width
                        let predictedDx = value.predictedEndTranslation.width
                        let shouldDismiss = dx >= threshold || predictedDx >= threshold * 2.1

                        if shouldDismiss {
                            isDismissing = true
                            hapticTick += 1
                            withAnimation(AppMotion.spring(response: 0.24, dampingFraction: 0.92, reduceMotion: reduceMotion)) {
                                dragOffset = reduceMotion ? 0 : max(viewWidth, 360)
                                dragProgress?.wrappedValue = 1
                            }
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: reduceMotion ? 0 : 180_000_000)
                                onDismiss()
                                dragOffset = 0
                                isDismissing = false
                            }
                        } else {
                            withAnimation(AppMotion.spring(response: 0.28, dampingFraction: 0.86, reduceMotion: reduceMotion)) {
                                dragOffset = 0
                                dragProgress?.wrappedValue = 0
                            }
                        }
                    }
            )
            .sensoryFeedback(.impact(weight: .light), trigger: hapticTick)
    }
}

extension View {
    /// 通用左边缘右滑返回（带跟手位移、左侧阴影、视差进度回传与回弹；避免与页面内横向滚动冲突）
    func edgeSwipeBack(
        edgeWidth: CGFloat = 32,
        threshold: CGFloat = 95,
        dragProgress: Binding<CGFloat>? = nil,
        onDismiss: @escaping () -> Void
    ) -> some View {
        modifier(
            EdgeSwipeBackModifier(
                edgeWidth: edgeWidth,
                threshold: threshold,
                dragProgress: dragProgress,
                onDismiss: onDismiss
            )
        )
    }
}
