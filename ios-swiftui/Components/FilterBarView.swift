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
