import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct AIAssistantView: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.colorScheme) private var scheme

    var returnTab: MainTab = .recipes
    var swipeProgress: Binding<CGFloat>? = nil
    var onSwipeReturn: (() -> Void)? = nil
    var onReturn: (() -> Void)? = nil

    @State private var inputText = ""
    @State private var showAISettings = false
    @State private var categoryPickerTarget: RecipeCategoryPickerTarget?
    @State private var pendingAttachment: AIAttachment?
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var pendingDuplicateDraft: DuplicateRecipeDraftAlert?

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pendingAttachment != nil
    }

    private var dynamicPrompts: [(label: String, query: String, tint: Color)] {
        let counts = store.expiryAlertCounts
        let lowCount = store.lowStockCount
        var list: [(String, String, Color)] = []
        if counts.expired > 0 {
            list.append(("已过期 \(counts.expired) 项", "今天哪些快过期？", .red))
        } else if counts.soon > 0 {
            list.append(("临期 \(counts.soon) 项", "今天哪些快过期？", .orange))
        } else {
            list.append(("查看效期预警", "今天哪些快过期？", .primary))
        }
        if lowCount > 0 {
            list.append(("补货清单 (\(lowCount))", "哪些原料需要补货？", .orange))
        } else {
            list.append(("检查仓库库存", "哪些原料需要补货？", .primary))
        }
        list.append(("收藏配方", "我收藏了哪些配方？", .primary))
        list.append(("门店总览", "门店数据总览", .primary))
        if let first = store.state.recipes.first {
            list.append(("\(first.name)怎么做？", "\(first.name)怎么做？", .primary))
        }
        return list
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if store.messages.isEmpty {
                            welcomeCard
                        } else {
                            ForEach(store.messages) { msg in
                                messageRow(msg)
                                    .id(msg.id)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: store.messages.count) { _, _ in
                    if let last = store.messages.last {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                aiBottomDock
            }
            .background {
                AmbientBackgroundView()
            }
            .navigationTitle("AI 门店助手")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showAISettings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("AI 设置")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("清空") {
                        store.clearAIChat()
                    }
                    .disabled(store.messages.isEmpty)
                }
            }
            .sheet(isPresented: $showAISettings) {
                AISettingsSheet(ai: $store.state.settings.ai)
                    .glassSheetStyle()
                    .tint(AppTheme.brand(for: scheme))
            }
            .sheet(item: $categoryPickerTarget) { target in
                AIRecipeCategoryPickerSheet(
                    recipeName: target.recipeName,
                    categories: store.state.settings.recipeCategories
                ) { chosenCategory in
                    handleConfirmRecipeDraft(
                        messageId: target.messageId,
                        cardId: target.cardId,
                        categoryOverride: chosenCategory
                    )
                }
                .glassSheetStyle()
                .tint(AppTheme.brand(for: scheme))
            }
            .alert(
                "已存在同名配方",
                isPresented: Binding(
                    get: { pendingDuplicateDraft != nil },
                    set: { if !$0 { pendingDuplicateDraft = nil } }
                ),
                presenting: pendingDuplicateDraft
            ) { info in
                Button("更新为新版本") {
                    store.confirmRecipeDraft(
                        messageId: info.messageId,
                        cardId: info.cardId,
                        categoryOverride: info.categoryOverride,
                        replaceExistingId: info.existing.id
                    )
                    pendingDuplicateDraft = nil
                }
                Button("取消", role: .cancel) {
                    pendingDuplicateDraft = nil
                }
            } message: { info in
                Text("配方库中已有「\(info.existing.name)」（当前 v\(info.existing.currentVersion)），是否更新为新版本 v\(info.existing.currentVersion + 1)？旧版本将自动存入历史配方。")
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    await handlePickedPhoto(newItem)
                    photoItem = nil
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.pdf, .plainText, .text, .commaSeparatedText, .json],
                allowsMultipleSelection: false
            ) { result in
                handleImportedFile(result)
            }
        }
        .edgeSwipeBack(dragProgress: swipeProgress) {
            (onSwipeReturn ?? onReturn)?()
        }
    }

    private var aiBottomDock: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                GlassControlGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(dynamicPrompts, id: \.label) { item in
                            Button {
                                store.sendAIMessage(item.query)
                            } label: {
                                Text(item.label)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(item.tint)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .glassControl(in: Capsule(), interactive: true)
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            inputText = """
品名：
分类：
规格：中杯
原料配比：

制作步骤：

"""
                        } label: {
                            Label("导入模板", systemImage: "doc.badge.plus")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.brand(for: scheme))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .glassControl(in: Capsule(), interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("插入配方导入模板")
                    }
                }
                .padding(.horizontal, 16)
            }

            if let att = pendingAttachment {
                HStack(spacing: 8) {
                    if let img = att.previewImage {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    } else {
                        Image(systemName: att.isPdf ? "doc.richtext" : "doc.text")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.brand(for: scheme))
                            .frame(width: 28, height: 28)
                            .background(Color.primary.opacity(scheme == .dark ? 0.12 : 0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    Text(att.name)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Button {
                        pendingAttachment = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("移除附件")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 16)
            }

            GlassControlGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        onReturn?()
                    } label: {
                        Image(systemName: returnTab.systemImage)
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 52, height: 52)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassControl(in: Circle(), interactive: true)
                    .accessibilityLabel("返回\(returnTab.title)")

                    HStack(alignment: .bottom, spacing: 6) {
                        Menu {
                            Button {
                                showPhotoPicker = true
                            } label: {
                                Label("选择配方图片", systemImage: "photo")
                            }
                            Button {
                                showFileImporter = true
                            } label: {
                                Label("选择配方文档 / PDF", systemImage: "doc")
                            }
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(AppTheme.brand(for: scheme))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("添加图片或文档")

                        TextField("提问，或点 + 上传图片/文档...", text: $inputText, axis: .vertical)
                            .font(.body)
                            .textFieldStyle(.plain)
                            .lineLimit(1...5)
                            .padding(.vertical, 8)
                            .frame(minHeight: 38)

                        Button(action: send) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(AppTheme.onBrand(for: scheme))
                                .frame(width: 38, height: 38)
                                .background(
                                    AppTheme.brand(for: scheme).opacity(canSend ? 1 : 0.42),
                                    in: Circle()
                                )
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                        .accessibilityLabel("发送问题")
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 7)
                    .padding(.vertical, 7)
                    .frame(minHeight: 52)
                    .glassControl(in: RoundedRectangle(cornerRadius: 26, style: .continuous), interactive: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .padding(.top, 6)
    }

    private var replyMode: String {
        let m = store.state.settings.ai.replyMode
        return (m == "local" || m == "cloud") ? m : "auto"
    }

    private var replyModeHint: String {
        let cloudReady = store.state.settings.ai.isConfigured
        switch replyMode {
        case "local": return "仅本地离线：秒回门店数据，不调用云端"
        case "cloud": return cloudReady ? "云端模型：每次交由大模型回复" : "未配置云端模型，当前回退本地离线"
        default: return cloudReady ? "自动模式：本地秒回 + 云端大模型" : "离线模式：本地秒回 + 快捷录入"
        }
    }

    private var replyModeSwitch: some View {
        HStack(spacing: 8) {
            Text("回复模式")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Picker("回复模式", selection: Binding(
                get: { replyMode },
                set: { store.setAIReplyMode($0) }
            )) {
                Text("自动").tag("auto")
                Text("离线").tag("local")
                Text("云端").tag("cloud")
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 220)
        }
    }

    private var welcomeCard: some View {
        let alertCount = store.expiryAlertCount
        let lowCount = store.lowStockCount
        let favCount = store.state.recipes.filter(\.favorite).count

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(AppTheme.brand(for: scheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tea Space 门店助手")
                        .font(.headline.weight(.bold))
                    Text(replyModeHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            replyModeSwitch

            HStack(spacing: 8) {
                statBtn(label: "临期/过期", value: alertCount, tint: alertCount > 0 ? .red : .primary, query: "今天哪些快过期？")
                statBtn(label: "需补货", value: lowCount, tint: lowCount > 0 ? .orange : .primary, query: "哪些原料需要补货？")
                statBtn(label: "收藏配方", value: favCount, tint: .primary, query: "我收藏了哪些配方？")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("试试这样说（直接录入 / 调整）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                exampleRow("开封一盒鲜牛奶，明天过期")
                exampleRow("黑糖珍珠少了 2 袋")
                exampleRow("看看缺货和今天临期的")
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func statBtn(label: String, value: Int, tint: Color, query: String) -> some View {
        Button {
            store.sendAIMessage(query)
        } label: {
            VStack(spacing: 2) {
                Text("\(value)")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(tint)
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(scheme == .dark ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func exampleRow(_ text: String) -> some View {
        Button {
            store.sendAIMessage(text)
        } label: {
            Text("“\(text)”")
                .font(.subheadline)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.primary.opacity(scheme == .dark ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func send() {
        let q = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let att = pendingAttachment
        guard !q.isEmpty || att != nil else { return }
        store.sendAIMessage(q, attachment: att)
        inputText = ""
        pendingAttachment = nil
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let uiImage = UIImage(data: data) else {
            store.showToast("读取图片失败", isError: true)
            return
        }
        let maxSide: CGFloat = 1280
        let size = uiImage.size
        let scale = min(1, maxSide / max(size.width, size.height))
        let targetSize = CGSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let compressed = renderer.jpegData(withCompressionQuality: 0.8) { _ in
            uiImage.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        let preview = UIImage(data: compressed) ?? uiImage
        pendingAttachment = AIAttachment(
            name: "配方图片.jpg",
            mimeType: "image/jpeg",
            isImage: true,
            isPdf: false,
            base64: compressed.base64EncodedString(),
            textContent: nil,
            previewImage: preview
        )
    }

    private func handleImportedFile(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        let secured = url.startAccessingSecurityScopedResource()
        defer { if secured { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else {
            store.showToast("读取文件失败", isError: true)
            return
        }
        if data.count > 8 * 1024 * 1024 {
            store.showToast("文件过大，请控制在 8MB 以内", isError: true)
            return
        }
        let name = url.lastPathComponent
        if url.pathExtension.lowercased() == "pdf" {
            pendingAttachment = AIAttachment(
                name: name,
                mimeType: "application/pdf",
                isImage: false,
                isPdf: true,
                base64: data.base64EncodedString(),
                textContent: nil,
                previewImage: nil
            )
            return
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            store.showToast("无法识别文档编码，请使用 UTF-8 文本", isError: true)
            return
        }
        pendingAttachment = AIAttachment(
            name: name,
            mimeType: "text/plain",
            isImage: false,
            isPdf: false,
            base64: nil,
            textContent: String(text.prefix(12000)),
            previewImage: nil
        )
    }

    private func messageRow(_ msg: ChatMessage) -> some View {
        HStack {
            if msg.isUser { Spacer(minLength: 48) }
            VStack(alignment: .leading, spacing: 8) {
                Text(msg.text)
                    .font(.subheadline)
                    .foregroundStyle(msg.isUser ? AppTheme.onBrand(for: scheme) : .primary)

                if !msg.isUser {
                    ForEach(msg.cards) { card in
                        cardView(card, messageId: msg.id)
                    }

                    if !msg.pending {
                        Divider().opacity(0.4)
                        HStack {
                            Text(msg.source == "cloud" ? "云端模型" : "本地离线")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                copyMessageContent(msg)
                            } label: {
                                Text("复制")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.brand(for: scheme))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                msg.isUser
                    ? AnyShapeStyle(AppTheme.brand(for: scheme))
                    : AnyShapeStyle(Color(.secondarySystemGroupedBackground)),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            if !msg.isUser { Spacer(minLength: 24) }
        }
    }

    private func handleConfirmRecipeDraft(messageId: UUID, cardId: UUID, categoryOverride: String? = nil) {
        guard let mIdx = store.messages.firstIndex(where: { $0.id == messageId }),
              let cIdx = store.messages[mIdx].cards.firstIndex(where: { $0.id == cardId }) else { return }
        let card = store.messages[mIdx].cards[cIdx]
        guard !card.done else { return }
        let draftName = (card.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draftName.isEmpty else {
            store.confirmRecipeDraft(messageId: messageId, cardId: cardId, categoryOverride: categoryOverride)
            return
        }
        if let existing = store.findRecipeByName(draftName) {
            let variants = (card.variants ?? []).filter { !$0.size.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            let chosenCat = (categoryOverride ?? card.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let finalCat = chosenCat.isEmpty ? (store.state.settings.recipeCategories.first ?? "经典奶茶") : chosenCat
            let primary = variants.first ?? CupVariant(size: "中杯", ingredients: "", steps: "")
            let candidate = Recipe(
                id: existing.id,
                name: existing.name,
                category: finalCat,
                size: primary.size,
                favorite: existing.favorite,
                ingredients: primary.ingredients,
                steps: primary.steps,
                variants: variants.isEmpty ? [primary] : variants
            )
            if store.isSameRecipeContent(existing, candidate) {
                store.messages[mIdx].cards[cIdx].done = true
                store.messages[mIdx].cards[cIdx].category = existing.category
                store.messages[mIdx].cards[cIdx].categoryNeedsPick = false
                store.messages[mIdx].cards[cIdx].recipeId = existing.id
                store.saveAIMessages()
                store.showToast("配方「\(existing.name)」与现有内容完全一致，无需更新")
                return
            }
            pendingDuplicateDraft = DuplicateRecipeDraftAlert(
                messageId: messageId,
                cardId: cardId,
                categoryOverride: categoryOverride,
                existing: existing
            )
            return
        }
        store.confirmRecipeDraft(messageId: messageId, cardId: cardId, categoryOverride: categoryOverride)
    }

    private func copyMessageContent(_ msg: ChatMessage) {
        var recipeTexts: [String] = []
        var recipeNames: [String] = []
        var recipeSizes: [String] = []

        for card in msg.cards {
            if card.type == "recipe",
               let rId = card.recipeId,
               let recipe = store.state.recipes.first(where: { $0.id == rId }) {
                let variants = recipe.variants.isEmpty
                    ? [CupVariant(size: recipe.size, ingredients: recipe.ingredients, steps: recipe.steps)]
                    : recipe.variants
                let activeSize = card.size ?? store.selectedSizes[recipe.id] ?? variants[0].size
                let activeVar = variants.first { $0.size == activeSize } ?? variants[0]
                let name = recipe.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalName = name.isEmpty ? "未命名配方" : name
                let cat = recipe.category.trimmingCharacters(in: .whitespacesAndNewlines)
                var lines = [
                    "【\(finalName)】\(cat.isEmpty ? "" : " · \(cat)")（\(activeVar.size)）",
                    activeVar.ingredients.isEmpty ? "暂未填写原料" : activeVar.ingredients
                ]
                if !activeVar.steps.isEmpty {
                    lines.append("")
                    lines.append("制作步骤：")
                    lines.append(activeVar.steps)
                }
                recipeTexts.append(lines.joined(separator: "\n"))
                recipeNames.append(finalName)
                recipeSizes.append(activeVar.size)
            } else if card.type == "recipeDraft" {
                let variants = card.variants ?? []
                let activeSize = card.size ?? variants.first?.size ?? "大杯"
                let activeVar = variants.first { $0.size == activeSize } ?? variants.first
                let name = (card.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let finalName = name.isEmpty ? "未命名配方" : name
                let cat = (card.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let sizeLabel = activeVar?.size ?? activeSize
                let ingredients = activeVar?.ingredients ?? ""
                let steps = activeVar?.steps ?? ""
                var lines = [
                    "【\(finalName)】\(cat.isEmpty ? "" : " · \(cat)")（\(sizeLabel)）",
                    ingredients.isEmpty ? "暂未填写原料" : ingredients
                ]
                if !steps.isEmpty {
                    lines.append("")
                    lines.append("制作步骤：")
                    lines.append(steps)
                }
                recipeTexts.append(lines.joined(separator: "\n"))
                recipeNames.append(finalName)
                recipeSizes.append(sizeLabel)
            }
        }

        if !recipeTexts.isEmpty {
            UIPasteboard.general.string = recipeTexts.joined(separator: "\n\n")
            if recipeTexts.count == 1 {
                store.showToast("已复制配方「\(recipeNames[0])」（\(recipeSizes[0])）")
            } else {
                store.showToast("已复制 \(recipeTexts.count) 款配方")
            }
        } else {
            UIPasteboard.general.string = msg.text
            store.showToast("已复制回答")
        }
    }

    @ViewBuilder
    private func cardView(_ card: AIChatCard, messageId: UUID) -> some View {
        switch card.type {
        case "recipe":
            if let rId = card.recipeId, let recipe = store.state.recipes.first(where: { $0.id == rId }) {
                let variants = recipe.variants.isEmpty
                    ? [CupVariant(size: recipe.size, ingredients: recipe.ingredients, steps: recipe.steps)]
                    : recipe.variants
                let activeSize = card.size ?? store.selectedSizes[recipe.id] ?? variants[0].size
                let activeVar = variants.first { $0.size == activeSize } ?? variants[0]
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(recipe.name).font(.subheadline.weight(.bold))
                        Spacer()
                        Text(recipe.category).font(.caption2).foregroundStyle(.secondary)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(variants, id: \.size) { v in
                                let isActive = v.size == activeVar.size
                                Button {
                                    store.switchAICardRecipeSize(messageId: messageId, cardId: card.id, recipeId: recipe.id, size: v.size)
                                } label: {
                                    Text(v.size)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .foregroundStyle(isActive ? AppTheme.onBrand(for: scheme) : .primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background {
                                            if isActive {
                                                Capsule().fill(AppTheme.brand(for: scheme))
                                            }
                                        }
                                        .conditionalGlassPill(!isActive)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Text(activeVar.ingredients.isEmpty ? "暂未填写原料" : activeVar.ingredients)
                        .font(.caption)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(scheme == .dark ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    if !activeVar.steps.isEmpty {
                        Text(activeVar.steps).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(scheme == .dark ? 0.06 : 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

        case "recipeList":
            let ids = card.recipeIds ?? []
            let list = ids.compactMap { id in store.state.recipes.first { $0.id == id } }
            if !list.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(list) { r in
                            Button {
                                store.showRecipeInAI(r)
                            } label: {
                                Text(r.name)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .softActionPill(tint: AppTheme.brand(for: scheme))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

        case "expiry":
            let ids = (card.expiredIds ?? []) + (card.soonIds ?? [])
            let batches = ids.compactMap { id in store.state.batches.first { $0.id == id } }
            if !batches.isEmpty {
                VStack(spacing: 6) {
                    ForEach(batches) { b in
                        let info = DateHelper.expiryInfo(for: b, warnMinutes: store.state.settings.expiryWarningMinutes)
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(b.name).font(.caption.weight(.semibold))
                                Text("\(b.storage) · \(info.badgeText)").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("核销") {
                                store.deleteBatch(b.id)
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.red)
                        }
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(scheme == .dark ? 0.06 : 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

        case "stock":
            let ids = card.itemIds ?? []
            let items = ids.compactMap { id in store.state.inventory.first { $0.id == id } }
            if !items.isEmpty {
                VStack(spacing: 6) {
                    ForEach(items) { item in
                        let suggest = max(1, (item.minQty * 2 - item.qty).rounded())
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.name).font(.caption.weight(.semibold))
                                Text("剩 \(item.formattedQty)\(item.unit) · 建议补 \(InventoryItem.formatNumber(suggest))\(item.unit)")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("+1 入库") {
                                store.adjustStock(id: item.id, delta: 1)
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppTheme.brand(for: scheme))
                        }
                    }
                    HStack {
                        Spacer()
                        Button("复制补货清单") {
                            let text = "补货清单：\n" + items.map { item in
                                let suggest = max(1, (item.minQty * 2 - item.qty).rounded())
                                return "• \(item.name)：剩 \(item.formattedQty)\(item.unit)，建议补 \(InventoryItem.formatNumber(suggest))\(item.unit)"
                            }.joined(separator: "\n")
                            UIPasteboard.general.string = text
                            store.showToast("已复制补货清单")
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.brand(for: scheme))
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(scheme == .dark ? 0.06 : 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

        case "expiryDraft":
            VStack(alignment: .leading, spacing: 8) {
                if card.done {
                    Text("✓ 已写入效期：\(card.name ?? "")（\(card.displayExpiry ?? "")）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    Text(card.name ?? "").font(.subheadline.weight(.bold))
                    Text("保存：\(card.storage ?? "冷藏") · 到期：\(card.displayExpiry ?? "")")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("确认记录") {
                            store.confirmExpiryDraft(messageId: messageId, cardId: card.id)
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.onBrand(for: scheme))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(AppTheme.brand(for: scheme), in: Capsule())
                        Button("取消") {
                            store.dismissAICard(messageId: messageId, cardId: card.id)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(scheme == .dark ? 0.06 : 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

        case "stockDraft":
            VStack(alignment: .leading, spacing: 8) {
                if card.done {
                    Text("✓ 已更新库存：\(card.name ?? "")（\(InventoryItem.formatNumber(card.nextQty ?? 0))\(card.unit ?? "")）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    Text("\(card.name ?? "") · \(card.opLabel ?? "")").font(.subheadline.weight(.bold))
                    Text("当前 \(InventoryItem.formatNumber(card.prevQty ?? 0))\(card.unit ?? "") → 更新后 \(InventoryItem.formatNumber(card.nextQty ?? 0))\(card.unit ?? "")")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("确认更新") {
                            store.confirmStockDraft(messageId: messageId, cardId: card.id)
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.onBrand(for: scheme))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(AppTheme.brand(for: scheme), in: Capsule())
                        Button("取消") {
                            store.dismissAICard(messageId: messageId, cardId: card.id)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(scheme == .dark ? 0.06 : 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

        case "recipeDraft":
            let variants = card.variants ?? []
            let activeSize = card.size ?? variants.first?.size ?? "大杯"
            let activeVar = variants.first { $0.size == activeSize } ?? variants.first
            let trimmedCat = (card.category ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let needsCategoryPick = (card.categoryNeedsPick == true) || trimmedCat.isEmpty
            VStack(alignment: .leading, spacing: 8) {
                if card.done {
                    Text("✓ 已添加到配方库：\(card.name ?? "")（\(trimmedCat.isEmpty ? (store.state.settings.recipeCategories.first ?? "经典奶茶") : trimmedCat)）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    HStack {
                        Text(card.name ?? "未命名配方").font(.subheadline.weight(.bold))
                        Spacer()
                        Text(needsCategoryPick ? "待选择分类" : trimmedCat)
                            .font(.caption2.weight(needsCategoryPick ? .semibold : .regular))
                            .foregroundStyle(needsCategoryPick ? Color.orange : .secondary)
                    }
                    if variants.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(variants, id: \.size) { v in
                                    let isActive = v.size == activeVar?.size
                                    Button {
                                        store.switchAIDraftRecipeSize(messageId: messageId, cardId: card.id, size: v.size)
                                    } label: {
                                        Text(v.size)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .foregroundStyle(isActive ? AppTheme.onBrand(for: scheme) : .primary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background {
                                                if isActive {
                                                    Capsule().fill(AppTheme.brand(for: scheme))
                                                }
                                            }
                                            .conditionalGlassPill(!isActive)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    } else if let sz = activeVar?.size {
                        Text("规格：\(sz)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    if let av = activeVar {
                        Text(av.ingredients.isEmpty ? "暂未填写原料" : av.ingredients)
                            .font(.caption)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(scheme == .dark ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        if !av.steps.isEmpty {
                            Text(av.steps).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Button("确认添加配方") {
                            if needsCategoryPick {
                                categoryPickerTarget = RecipeCategoryPickerTarget(
                                    messageId: messageId,
                                    cardId: card.id,
                                    recipeName: card.name ?? "未命名配方"
                                )
                            } else {
                                handleConfirmRecipeDraft(messageId: messageId, cardId: card.id)
                            }
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.onBrand(for: scheme))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(AppTheme.brand(for: scheme), in: Capsule())
                        Button("取消") {
                            store.dismissAICard(messageId: messageId, cardId: card.id)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(scheme == .dark ? 0.06 : 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

        default:
            EmptyView()
        }
    }
}

struct AISettingsSheet: View {
    @EnvironmentObject private var store: ShopStore
    @Environment(\.dismiss) private var dismiss
    @Binding var ai: AISettings

    var body: some View {
        NavigationStack {
            List {
                Section("回复模式") {
                    Picker("回复模式", selection: Binding(
                        get: { (ai.replyMode == "local" || ai.replyMode == "cloud") ? ai.replyMode : "auto" },
                        set: { ai.replyMode = $0 }
                    )) {
                        Text("自动").tag("auto")
                        Text("离线").tag("local")
                        Text("云端").tag("cloud")
                    }
                    .pickerStyle(.segmented)
                    Text("自动：本地秒回，复杂问题交云端；离线：只用本地，不调用云端；云端：每次交大模型回复。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .glassSheetRowBackground()

                Section("混合模式（Keychain 安全存储）") {
                    Toggle("启用云端大模型", isOn: $ai.enabled)
                    Picker("接口协议", selection: $ai.provider) {
                        Text("Google Gemini").tag("gemini")
                        Text("OpenAI 兼容接口").tag("openai")
                    }
                    .onChange(of: ai.provider) { _, newProv in
                        if newProv == "openai" && ai.apiUrl.contains("googleapis.com") {
                            ai.apiUrl = "https://api.openai.com/v1/chat/completions"
                            ai.model = "gpt-4o-mini"
                        } else if newProv == "gemini" && ai.apiUrl.contains("openai.com") {
                            ai.apiUrl = "https://generativelanguage.googleapis.com/v1beta/models"
                            ai.model = "gemini-2.5-flash"
                        }
                    }
                }
                .glassSheetRowBackground()

                Section("模型参数") {
                    TextField("API 地址（HTTPS）", text: $ai.apiUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("模型名称", text: $ai.model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API Key", text: $ai.apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .glassSheetRowBackground()
            }
            .insetGroupedSheetList()
            .navigationTitle("AI 助手与模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        ai.apiUrl = ai.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                        ai.model = ai.model.trimmingCharacters(in: .whitespacesAndNewlines)
                        ai.apiKey = ai.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.saveNow()
                        if store.isCloudSignedIn {
                            let aiSnap = ai
                            store.markUserSyncPending("aiConfig")
                            Task {
                                _ = await store.cloudUpdateUserPrefs(aiConfig: aiSnap)
                            }
                        }
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct DuplicateRecipeDraftAlert: Identifiable {
    let messageId: UUID
    let cardId: UUID
    let categoryOverride: String?
    let existing: Recipe
    var id: UUID { cardId }
}

private struct RecipeCategoryPickerTarget: Identifiable {
    let messageId: UUID
    let cardId: UUID
    let recipeName: String

    var id: UUID { cardId }
}

private struct AIRecipeCategoryPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    let recipeName: String
    let categories: [String]
    let onSelect: (String) -> Void

    @State private var customCategory = ""

    private var trimmedCustom: String {
        customCategory.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("未能自动识别「\(recipeName)」所属分类，请选择已有分类或新建分类后入库。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .glassSheetRowBackground()

                if !categories.isEmpty {
                    Section("已有分类") {
                        ForEach(categories, id: \.self) { cat in
                            Button {
                                onSelect(cat)
                                dismiss()
                            } label: {
                                HStack {
                                    Text(cat)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                    .glassSheetRowBackground()
                }

                Section("或新建分类") {
                    TextField("输入新分类名称（如 季节限定）", text: $customCategory)
                    Button {
                        guard !trimmedCustom.isEmpty else { return }
                        onSelect(trimmedCustom)
                        dismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Text("使用新分类并添加")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(trimmedCustom.isEmpty ? .secondary : AppTheme.brand(for: scheme))
                            Spacer()
                        }
                    }
                    .disabled(trimmedCustom.isEmpty)
                }
                .glassSheetRowBackground()
            }
            .insetGroupedSheetList()
            .navigationTitle("选择配方分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
