import SwiftUI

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
            .insetGroupedSheetList()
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

extension Set where Element == String {
    mutating func toggleMembership(_ id: String) {
        if contains(id) {
            remove(id)
        } else {
            insert(id)
        }
    }
}
