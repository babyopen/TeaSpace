import SwiftUI

/// 通用横滑筛选胶囊栏（配方 / 仓库 / 备料共用）
struct FilterBarView: View {
    let options: [String]
    @Binding var selection: String
    var verticalPadding: CGFloat = 2

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassControlGroup(spacing: 8) {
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
struct SearchableBatchToolbarModifier<Trailing: ToolbarContent>: ViewModifier {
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
                trailing: trailing
            )
        )
    }
}

// MARK: - 批量选择与批量操作共用组件

/// 列表卡片左侧圆形勾选指示器
struct BatchCheckCircle: View {
    @Environment(\.colorScheme) private var scheme
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(isSelected ? AppTheme.brand(for: scheme) : Color.clear)
                .frame(width: 24, height: 24)
            Circle()
                .strokeBorder(
                    isSelected ? AppTheme.brand(for: scheme) : Color.secondary.opacity(0.45),
                    lineWidth: isSelected ? 0 : 1.75
                )
                .frame(width: 24, height: 24)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppTheme.onBrand(for: scheme))
            }
        }
        .accessibilityHidden(true)
    }
}

/// 底部悬浮批量操作按钮描述
struct BatchActionItem: Identifiable {
    let id: String
    let title: String
    var isDestructive: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void
}

/// 系统原生底部批量操作工具栏（iOS 26/27 自动与悬浮 Tab Bar 衔接）
struct BatchBottomToolbarModifier: ViewModifier {
    let isActive: Bool
    let hideTabBar: Bool
    let items: [BatchActionItem]

    func body(content: Content) -> some View {
        content
            .toolbar(hideTabBar ? .hidden : .visible, for: .tabBar)
            .toolbar {
                if isActive {
                    ToolbarItemGroup(placement: .bottomBar) {
                        ForEach(items) { item in
                            Button(role: item.isDestructive ? .destructive : nil, action: item.action) {
                                Text(item.title)
                                    .lineLimit(1)
                            }
                            .accessibilityLabel(item.title)
                            .tint(item.isDestructive ? Color(.systemRed) : nil)
                            .disabled(item.isDisabled)
                        }
                    }
                }
            }
    }
}

extension View {
    func batchBottomToolbar(
        isActive: Bool,
        hideTabBar: Bool? = nil,
        items: [BatchActionItem]
    ) -> some View {
        modifier(
            BatchBottomToolbarModifier(
                isActive: isActive,
                hideTabBar: hideTabBar ?? isActive,
                items: items
            )
        )
    }
}

/// 批量移动分类弹窗（可选已有分类或新建分类名）
struct BatchMoveCategorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let title: String
    let selectedCount: Int
    let categories: [String]
    let onConfirm: (String) -> Void

    @State private var chosenCategory: String
    @State private var customCategory: String = ""

    init(
        title: String,
        selectedCount: Int,
        categories: [String],
        onConfirm: @escaping (String) -> Void
    ) {
        self.title = title
        self.selectedCount = selectedCount
        self.categories = categories
        self.onConfirm = onConfirm
        _chosenCategory = State(initialValue: "") // 不预选，防止误触直接移错分类
    }

    private var effectiveCategory: String {
        let custom = customCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? chosenCategory : custom
    }

    var body: some View {
        NavigationStack {
            List {
                if !categories.isEmpty {
                    Section("选择目标分类") {
                        ForEach(categories, id: \.self) { cat in
                            let isSelected = customCategory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && chosenCategory == cat
                            Button {
                                customCategory = ""
                                chosenCategory = cat
                            } label: {
                                HStack {
                                    Text(cat)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(AppTheme.brand(for: scheme))
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .glassSheetRowBackground()
                }

                Section("或新建分类") {
                    TextField("输入新分类名称（留空则使用上方选择）", text: $customCategory)
                }
                .glassSheetRowBackground()
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("移动(\(selectedCount))") {
                        let target = effectiveCategory
                        guard !target.isEmpty else { return }
                        onConfirm(target)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(effectiveCategory.isEmpty)
                }
            }
        }
    }
}
