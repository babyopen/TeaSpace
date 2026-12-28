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
            .padding(.vertical, verticalPadding)
        }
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

/// 顶部批量选择工具条（全选当前 / 已选计数 / 取消）
struct BatchSelectionToolbar: View {
    @Environment(\.colorScheme) private var scheme
    let selectedCount: Int
    let allVisibleSelected: Bool
    let hasVisibleItems: Bool
    let onToggleSelectAll: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onToggleSelectAll) {
                HStack(spacing: 5) {
                    Image(systemName: allVisibleSelected && hasVisibleItems ? "checkmark.circle.fill" : "circle")
                        .font(.subheadline.weight(.semibold))
                    Text(allVisibleSelected && hasVisibleItems ? "取消全选" : "全选当前")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(hasVisibleItems ? AppTheme.brand(for: scheme) : .secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .glassControl(in: Capsule(), interactive: hasVisibleItems)
            }
            .buttonStyle(.plain)
            .disabled(!hasVisibleItems)

            Spacer()

            Text("已选 \(selectedCount) 项")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)

            Spacer()

            Button(action: onCancel) {
                Text("取消")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassControl(in: Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
        }
    }
}

/// 底部悬浮批量操作按钮描述
struct BatchActionItem: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    var isDestructive: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void
}

/// 底部悬浮玻璃批量操作栏（仅交互栏使用 glassControl）
struct BatchActionBar: View {
    @Environment(\.colorScheme) private var scheme
    let items: [BatchActionItem]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(items) { item in
                let fg: Color = {
                    if item.isDisabled { return Color.secondary.opacity(0.45) }
                    return item.isDestructive ? AppTheme.statusDanger(for: scheme) : AppTheme.brand(for: scheme)
                }()
                Button(action: item.action) {
                    VStack(spacing: 3) {
                        Image(systemName: item.systemImage)
                            .font(.system(size: 16, weight: .semibold))
                        Text(item.title)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(fg)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(item.isDisabled)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .glassControl(in: Capsule(), interactive: true)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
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
        _chosenCategory = State(initialValue: categories.first ?? "")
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
