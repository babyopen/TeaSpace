import SwiftUI

struct RecipeHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let recipe: Recipe
    let onRestore: (String) -> Void

    @State private var pendingRestore: RecipeRevision?

    private var revisions: [RecipeRevision] {
        recipe.revisions ?? []
    }

    var body: some View {
        HistoryRecordSheet(
            title: "版本历史",
            sectionTitle: "历史快照（共 \(revisions.count) 条）",
            items: revisions,
            emptyTitle: "暂无历史版本",
            emptySystemImage: "clock",
            emptyDescription: "在「编辑配方」底部点击「保存为新版本」即可留档。",
            header: {
                Section("当前版本") {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("v\(recipe.currentVersion)")
                                    .font(.headline.weight(.bold))
                                Text("使用中")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(AppTheme.brand(for: scheme))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(AppTheme.brand(for: scheme).opacity(0.14), in: Capsule())
                            }
                            Text("\(recipe.name) · \(recipe.category)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(recipe.variants.count) 种杯型")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
                .glassSheetRowBackground()
            },
            rowSummary: { rev in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("v\(rev.version)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.primary)
                        Text(rev.source == "restore" ? "回滚备份" : (rev.source == "import" ? "导入更新" : (rev.source == "ai" ? "AI 录入" : "手动保存")))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                    if !rev.note.isEmpty {
                        Text(rev.note)
                            .font(.callout)
                            .foregroundStyle(.primary)
                    }
                    Text(rev.savedAt)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            },
            detail: { rev in
                let previewVars = rev.variants.isEmpty
                    ? [CupVariant(size: rev.size, ingredients: rev.ingredients, steps: rev.steps)]
                    : rev.variants
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(previewVars) { v in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("【\(v.size)】原料配比")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(v.ingredients.isEmpty ? "暂未填写" : v.ingredients)
                                .font(.callout)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            if !v.steps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("【\(v.size)】制作步骤")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 2)
                                Text(v.steps)
                                    .font(.callout)
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        Button {
                            pendingRestore = rev
                        } label: {
                            Label("恢复此版本", systemImage: "arrow.uturn.backward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.brand(for: scheme))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .softActionPill(tint: AppTheme.brand(for: scheme))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
            }
        )
        .confirmationDialog(
            "确认恢复到 v\(pendingRestore?.version ?? 1)？",
            isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("恢复此版本") {
                if let rev = pendingRestore {
                    onRestore(rev.id)
                }
                pendingRestore = nil
                dismiss()
            }
            Button("取消", role: .cancel) {
                pendingRestore = nil
            }
        } message: {
            Text("当前版本会先自动备份到历史记录，不会丢失。")
        }
    }
}


// MARK: - 配方内容智能分组与可读排版（零数据结构改动，直接解析多版本与步骤）

private enum RecipeBlockStyle {
    case slush    // 冰沙 / 冰饮 / 冷饮
    case noIce    // 去冰 / 常温
    case hot      // 热饮 / 温热
    case note     // 备注 / 提示
    case neutral

    var tint: Color {
        switch self {
        case .slush: return .cyan
        case .noIce: return .blue
        case .hot: return .orange
        case .note: return .yellow
        case .neutral: return .secondary
        }
    }

    var icon: String {
        switch self {
        case .slush: return "snowflake"
        case .noIce: return "drop.fill"
        case .hot: return "flame.fill"
        case .note: return "info.circle.fill"
        case .neutral: return "tag.fill"
        }
    }

    static func classify(_ title: String) -> RecipeBlockStyle {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("注") || t.hasPrefix("备注") || t.hasPrefix("提示") || t.hasPrefix("小贴士") {
            return .note
        }
        if t.contains("去冰") || t.contains("少冰") || t.contains("常温") {
            return .noIce
        }
        if t.contains("冰沙") || t.contains("冰饮") || t.contains("冷") || t.contains("正常冰") {
            return .slush
        }
        if t.contains("热") || t.contains("温") {
            return .hot
        }
        return .neutral
    }
}

private struct ParsedBlock {
    let title: String?
    let style: RecipeBlockStyle
    let lines: [String]
}

private func parseRecipeBlocks(_ raw: String) -> [ParsedBlock] {
    let normalized = raw
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
    let rawGroups = normalized
        .components(separatedBy: "\n\n")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }

    return rawGroups.map { group in
        let lines = group
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = lines.first else {
            return ParsedBlock(title: nil, style: .neutral, lines: [])
        }
        if (first.hasSuffix("：") || first.hasSuffix(":")) && lines.count > 1 {
            let cleanTitle = String(first.dropLast()).trimmingCharacters(in: .whitespaces)
            return ParsedBlock(
                title: cleanTitle,
                style: RecipeBlockStyle.classify(cleanTitle),
                lines: Array(lines.dropFirst())
            )
        }
        if let split = splitKeyValue(first) {
            let style = RecipeBlockStyle.classify(split.key)
            if style != .neutral && lines.count == 1 {
                return ParsedBlock(title: split.key, style: style, lines: [split.value])
            }
        }
        return ParsedBlock(title: nil, style: .neutral, lines: lines)
    }
}

private func splitKeyValue(_ line: String) -> (key: String, value: String)? {
    if let range = line.range(of: "：") {
        let k = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        let v = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        if !k.isEmpty && !v.isEmpty && k.count <= 8 {
            return (k, v)
        }
    }
    if let range = line.range(of: ":") {
        let k = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        let v = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        if !k.isEmpty && !v.isEmpty && k.count <= 8 {
            return (k, v)
        }
    }
    return nil
}

struct StructuredRecipeIngredientsView: View {
    @Environment(\.colorScheme) private var scheme
    let rawText: String

    private func sectionHeaderInfo(for line: String) -> (title: String, style: RecipeBlockStyle)? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix("：") || trimmed.hasSuffix(":") else { return nil }
        let title = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, title.count <= 8 else { return nil }
        let style = RecipeBlockStyle.classify(title)
        guard style != .neutral else { return nil }
        return (title, style)
    }

    var body: some View {
        let blocks = parseRecipeBlocks(rawText)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                VStack(alignment: .leading, spacing: 8) {
                    if let title = block.title {
                        HStack(spacing: 5) {
                            Image(systemName: block.style.icon)
                                .font(.caption.weight(.semibold))
                            Text(title)
                                .font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(block.style == .neutral ? AppTheme.brand(for: scheme) : block.style.tint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            (block.style == .neutral ? AppTheme.brand(for: scheme) : block.style.tint).opacity(scheme == .dark ? 0.22 : 0.14),
                            in: Capsule()
                        )
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(Array(block.lines.enumerated()), id: \.offset) { idx, line in
                            if let header = sectionHeaderInfo(for: line) {
                                HStack(spacing: 5) {
                                    Image(systemName: header.style.icon)
                                        .font(.caption.weight(.semibold))
                                    Text(header.title)
                                        .font(.subheadline.weight(.bold))
                                }
                                .foregroundStyle(header.style.tint)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    header.style.tint.opacity(scheme == .dark ? 0.22 : 0.14),
                                    in: Capsule()
                                )
                                .padding(.top, idx > 0 ? 6 : 0)
                            } else if line.hasPrefix("（") || line.hasPrefix("(") {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "lightbulb.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.top, 3)
                                    Text(line)
                                        .font(.callout)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.top, 2)
                            } else if let kv = splitKeyValue(line) {
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(kv.key)
                                        .font(.callout.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .frame(minWidth: 52, alignment: .leading)
                                    Text(kv.value)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                            } else {
                                Text(line)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .lineSpacing(4)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    (block.style == .neutral ? Color(.tertiarySystemFill) : block.style.tint.opacity(scheme == .dark ? 0.12 : 0.08)),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
        }
    }
}

struct StructuredRecipeStepsView: View {
    @Environment(\.colorScheme) private var scheme
    let rawText: String
    var customTags: [String] = []

    private let keywordRules: [(String, Color)] = [
        ("冷饮版", .cyan),
        ("冷饮", .cyan),
        ("冰沙版", .cyan),
        ("冰沙", .cyan),
        ("冰心", .cyan),
        ("冰饮版", .cyan),
        ("冰饮", .cyan),
        ("去冰版", .blue),
        ("去冰", .blue),
        ("少冰版", .teal),
        ("少冰", .teal),
        ("常温版", .teal),
        ("常温", .teal),
        ("热饮版", .orange),
        ("热饮", .orange),
        ("温热", .orange),
        ("冰糖", .pink),
        ("糖度", .pink),
        ("甜度", .pink),
        ("茶汤", .teal),
        ("茶底", .teal),
        ("奶底", .teal),
        ("基底", .teal),
        ("加料", .purple),
        ("配料", .purple),
        ("餐具", .green),
        ("冰", .cyan),
        ("热", .orange),
        ("小贴士", .yellow),
        ("注意", .yellow),
        ("备注", .yellow),
        ("提示", .yellow),
        ("注：", .yellow),
        ("注:", .yellow)
    ]

    var body: some View {
        let blocks = parseRecipeBlocks(rawText)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                let isNote = block.style == .note
                let accentColor = block.style == .neutral ? AppTheme.brand(for: scheme) : (isNote ? .orange : block.style.tint)

                VStack(alignment: .leading, spacing: 8) {
                    if let title = block.title {
                        HStack(spacing: 5) {
                            Image(systemName: block.style.icon)
                                .font(.caption.weight(.semibold))
                            Text(title)
                                .font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            accentColor.opacity(scheme == .dark ? 0.22 : 0.14),
                            in: Capsule()
                        )
                    }

                    ForEach(Array(block.lines.enumerated()), id: \.offset) { idx, line in
                        if idx > 0 && isVariantLineStart(line) {
                            Divider()
                                .opacity(0.45)
                                .padding(.vertical, 2)
                        }
                        Text(highlightedLine(line))
                            .font(.body)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    (isNote ? Color.orange.opacity(scheme == .dark ? 0.16 : 0.10) : (block.style == .neutral ? Color(.tertiarySystemFill) : block.style.tint.opacity(scheme == .dark ? 0.12 : 0.08))),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
        }
    }

    private var effectiveRules: [(String, Color)] {
        let builtInSet = Set(keywordRules.map { $0.0.trimmingCharacters(in: CharacterSet(charactersIn: "：:")) })
        var extra: [(String, Color)] = []
        var seen = builtInSet
        let accent = AppTheme.brand(for: scheme)
        for raw in customTags {
            let kw = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "：:"))
            guard !kw.isEmpty, !seen.contains(kw) else { continue }
            seen.insert(kw)
            extra.append((kw, accent))
        }
        extra.sort { $0.0.count > $1.0.count }
        return keywordRules + extra
    }

    private func isVariantLineStart(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return effectiveRules.contains { rule in
            let kw = rule.0
            if kw.hasSuffix("：") || kw.hasSuffix(":") {
                return trimmed.hasPrefix(kw)
            }
            return trimmed.hasPrefix("\(kw)：") || trimmed.hasPrefix("\(kw):")
        }
    }

    private func highlightedLine(_ line: String) -> AttributedString {
        var attributed = AttributedString(line)
        attributed.foregroundColor = .primary

        let trimmed = line.trimmingCharacters(in: .whitespaces)
        for (keyword, color) in effectiveRules {
            let cleanKeyword = keyword.trimmingCharacters(in: CharacterSet(charactersIn: "：:"))
            let matchedPrefix: String?
            if trimmed.hasPrefix("\(cleanKeyword)：") || trimmed.hasPrefix("\(cleanKeyword):") {
                matchedPrefix = cleanKeyword
            } else {
                matchedPrefix = nil
            }
            if let prefix = matchedPrefix,
               let range = attributed.range(of: prefix) {
                attributed[range].foregroundColor = color
                attributed[range].font = .body.weight(.bold)
                break
            }
        }
        return attributed
    }
}
