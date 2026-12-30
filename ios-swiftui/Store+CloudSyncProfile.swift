import Foundation
import CryptoKit


extension ShopStore {
    // MARK: - 账号级云同步（个人资料、头像、背景图、外观偏好、AI 配置与聊天记录）

    private func pendingUserSyncKey(for userId: String) -> String {
        "teaspace_pending_user_sync_\(Self.sanitizeStoreId(userId))"
    }

    func pendingUserSyncFields(for userId: String? = nil) -> Set<String> {
        guard let uid = userId ?? cloudUser?.userId, !uid.isEmpty else { return [] }
        let list = defaults.stringArray(forKey: pendingUserSyncKey(for: uid)) ?? []
        return Set(list)
    }

    func markUserSyncPending(_ field: String, userId: String? = nil) {
        guard let uid = userId ?? cloudUser?.userId, !uid.isEmpty else { return }
        userSyncSeq[field] = (userSyncSeq[field] ?? 0) + 1
        var set = pendingUserSyncFields(for: uid)
        set.insert(field)
        defaults.set(Array(set), forKey: pendingUserSyncKey(for: uid))
    }

    func clearUserSyncPending(_ field: String, userId: String? = nil, reqSeq: Int? = nil) {
        if let reqSeq, reqSeq != (userSyncSeq[field] ?? 0) { return }
        guard let uid = userId ?? cloudUser?.userId, !uid.isEmpty else { return }
        var set = pendingUserSyncFields(for: uid)
        if set.remove(field) != nil {
            if set.isEmpty {
                defaults.removeObject(forKey: pendingUserSyncKey(for: uid))
            } else {
                defaults.set(Array(set), forKey: pendingUserSyncKey(for: uid))
            }
        }
    }

    func isUserSyncPending(_ field: String, userId: String? = nil) -> Bool {
        pendingUserSyncFields(for: userId).contains(field)
    }

    /// Push-before-Pull：先补发本地尚未同步成功的账号级变更，避免被云端旧值覆盖
    func flushPendingUserSyncFields() async {
        guard isCloudSignedIn else { return }
        let pending = pendingUserSyncFields()
        guard !pending.isEmpty else { return }
        if pending.contains("customBg") {
            if state.settings.customBg.isEmpty {
                _ = await cloudUploadUserBg(dataUrl: "", clear: true)
            } else if let data = Self.readBgData(storeId: activeStoreId), !data.isEmpty {
                let dataUrl = "data:image/jpeg;base64,\(data.base64EncodedString())"
                _ = await cloudUploadUserBg(dataUrl: dataUrl, clear: false)
            }
        }
        if pending.contains("profile") || pending.contains("avatar") {
            _ = await cloudUpdateProfile(
                displayName: pending.contains("profile") ? state.account.userName : nil,
                phone: pending.contains("profile") ? state.account.phone : nil,
                avatar: pending.contains("avatar") ? state.account.avatar : nil
            )
        }
        if pending.contains("themeMode") || pending.contains("accentColor") || pending.contains("aiConfig") {
            _ = await cloudUpdateUserPrefs(
                themeMode: pending.contains("themeMode") ? state.settings.themeMode : nil,
                accentColor: pending.contains("accentColor") ? state.settings.accentColor : nil,
                aiConfig: pending.contains("aiConfig") ? state.settings.ai : nil
            )
        }
        if pending.contains("aiMessages") {
            _ = await cloudPushUserAiMessages(silent: true)
        }
    }

    private func userBgFileIdKey(for userId: String) -> String {
        "teaspace_user_bg_fid_\(Self.sanitizeStoreId(userId))"
    }

    private func activeBgOwnerKey(for storeId: String) -> String {
        "teaspace_active_bg_owner_\(Self.sanitizeStoreId(storeId))"
    }

    private func getCachedUserBgFileId(userId: String) -> String {
        defaults.string(forKey: userBgFileIdKey(for: userId)) ?? ""
    }

    private func setCachedUserBgFileId(_ fileId: String, userId: String) {
        if fileId.isEmpty {
            defaults.removeObject(forKey: userBgFileIdKey(for: userId))
        } else {
            defaults.set(fileId, forKey: userBgFileIdKey(for: userId))
        }
    }

    private func downloadRemoteUserBg(urlString: String, fileId: String, userId: String) async {
        guard let url = URL(string: urlString),
              url.scheme?.lowercased() == "https" else { return }
        let startSeq = userSyncSeq["customBg"] ?? 0
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard (userSyncSeq["customBg"] ?? 0) == startSeq,
                  !isUserSyncPending("customBg", userId: userId) else { return }
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(status), !data.isEmpty else { return }
            let sid = activeStoreId
            Self.writeBgData(data, storeId: sid)
            setCachedUserBgFileId(fileId, userId: userId)
            defaults.set(userId, forKey: activeBgOwnerKey(for: sid))
            let prevSuppress = suppressCloudAutoPush
            let prevApplying = isApplyingCloudPull
            suppressCloudAutoPush = true
            isApplyingCloudPull = true
            state.settings.customBg = Self.bgFileSentinel
            refreshCustomBgImage(from: Self.bgFileSentinel)
            saveNow(triggerCloudPush: false)
            isApplyingCloudPull = prevApplying
            suppressCloudAutoPush = prevSuppress
        } catch {
            // 下载失败时保留本地已有缓存
        }
    }

    func applySelfUserPayload(_ user: CloudUser?) {
        guard let user else { return }
        let prevSuppress = suppressCloudAutoPush
        let prevApplying = isApplyingCloudPull
        suppressCloudAutoPush = true
        isApplyingCloudPull = true

        var changed = false
        let pending = pendingUserSyncFields(for: user.userId)
        if !pending.contains("profile") {
            if !user.displayName.isEmpty && state.account.userName != user.displayName {
                state.account.userName = user.displayName
                changed = true
            }
            if let phone = user.phone, state.account.phone != phone {
                state.account.phone = phone
                changed = true
            }
        }
        if !pending.contains("avatar"), let avatar = user.avatar, state.account.avatar != avatar {
            state.account.avatar = avatar
            changed = true
        }
        if let prefs = user.prefs {
            if !pending.contains("themeMode"), let mode = prefs.themeMode, !mode.isEmpty, state.settings.themeMode != mode {
                state.settings.themeMode = mode
                changed = true
            }
            if !pending.contains("accentColor"), let accent = prefs.accentColor, state.settings.accentColor != accent {
                state.settings.accentColor = accent
                AppTheme.customAccentHex = accent
                changed = true
            }
            if !pending.contains("customBg") {
                let remoteFid = (prefs.customBgFileId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let remoteUrl = (prefs.customBgUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let cachedFid = getCachedUserBgFileId(userId: user.userId)
                if !remoteFid.isEmpty {
                    let hasLocal = (Self.readBgData(storeId: activeStoreId)?.isEmpty == false)
                    let activeOwner = defaults.string(forKey: activeBgOwnerKey(for: activeStoreId)) ?? ""
                    if cachedFid != remoteFid || !hasLocal || activeOwner != user.userId {
                        if !remoteUrl.isEmpty {
                            Task { [weak self] in
                                await self?.downloadRemoteUserBg(urlString: remoteUrl, fileId: remoteFid, userId: user.userId)
                            }
                        }
                    } else if state.settings.customBg != Self.bgFileSentinel {
                        state.settings.customBg = Self.bgFileSentinel
                        refreshCustomBgImage(from: Self.bgFileSentinel)
                        changed = true
                    }
                } else if prefs.customBgFileId != nil && !cachedFid.isEmpty {
                    Self.writeBgData(nil, storeId: activeStoreId)
                    setCachedUserBgFileId("", userId: user.userId)
                    defaults.removeObject(forKey: activeBgOwnerKey(for: activeStoreId))
                    state.settings.customBg = ""
                    refreshCustomBgImage(from: "")
                    changed = true
                }
            }
        }
        if !pending.contains("aiConfig"), let aiCfg = user.aiConfig, state.settings.ai != aiCfg {
            state.settings.ai = aiCfg
            changed = true
        }

        if changed {
            saveNow(triggerCloudPush: false)
        }
        isApplyingCloudPull = prevApplying
        suppressCloudAutoPush = prevSuppress
    }

    @discardableResult
    func cloudUpdateProfile(displayName: String? = nil, phone: String? = nil, avatar: String? = nil) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        let profileSeq = userSyncSeq["profile"] ?? 0
        let avatarSeq = userSyncSeq["avatar"] ?? 0
        var body: [String: Any] = [:]
        if let displayName { body["displayName"] = displayName }
        if let phone { body["phone"] = phone }
        if let avatar { body["avatar"] = avatar }
        let res = await cloudPost(action: "updateProfile", body: body)
        guard res.ok else { return (false, res.error) }
        if displayName != nil || phone != nil {
            clearUserSyncPending("profile", reqSeq: profileSeq)
        }
        if avatar != nil {
            clearUserSyncPending("avatar", reqSeq: avatarSeq)
        }
        if let updated = parseCloudUser(res.json["user"] as? [String: Any]) {
            cloudUser = updated
            persistCloudSessionCache()
        }
        return (true, "资料已同步")
    }

    @discardableResult
    func cloudUploadUserBg(dataUrl: String, clear: Bool = false) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn, let uid = cloudUser?.userId else { return (false, "请先登录") }
        let bgSeq = userSyncSeq["customBg"] ?? 0
        let body: [String: Any] = clear ? ["clear": true] : ["dataUrl": dataUrl]
        let res = await cloudPost(action: "uploadUserBg", body: body)
        guard res.ok else { return (false, res.error) }
        clearUserSyncPending("customBg", userId: uid, reqSeq: bgSeq)
        let nextFid = (res.json["customBgFileId"] as? String) ?? ""
        let nextUrl = (res.json["customBgUrl"] as? String) ?? ""
        setCachedUserBgFileId(nextFid, userId: uid)
        if clear || nextFid.isEmpty {
            defaults.removeObject(forKey: activeBgOwnerKey(for: activeStoreId))
        } else {
            defaults.set(uid, forKey: activeBgOwnerKey(for: activeStoreId))
        }
        if var u = cloudUser {
            var p = u.prefs ?? CloudUserPrefs()
            p.customBgFileId = nextFid
            p.customBgUrl = nextUrl
            u.prefs = p
            cloudUser = u
            persistCloudSessionCache()
        }
        return (true, clear ? "背景已恢复默认" : "背景已同步到云端")
    }

    @discardableResult
    func cloudUpdateUserPrefs(themeMode: String? = nil, accentColor: String? = nil, customBgFileId: String? = nil, aiConfig: AISettings? = nil) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        let themeSeq = userSyncSeq["themeMode"] ?? 0
        let accentSeq = userSyncSeq["accentColor"] ?? 0
        let aiSeq = userSyncSeq["aiConfig"] ?? 0
        var body: [String: Any] = [:]
        if let themeMode { body["themeMode"] = themeMode }
        if let accentColor { body["accentColor"] = accentColor }
        if let customBgFileId { body["customBgFileId"] = customBgFileId }
        if let aiConfig {
            body["aiConfig"] = [
                "enabled": aiConfig.enabled,
                "provider": aiConfig.provider,
                "apiUrl": aiConfig.apiUrl,
                "apiKey": aiConfig.apiKey,
                "model": aiConfig.model
            ]
        }
        let res = await cloudPost(action: "updateUserPrefs", body: body)
        guard res.ok else { return (false, res.error) }
        if themeMode != nil { clearUserSyncPending("themeMode", reqSeq: themeSeq) }
        if accentColor != nil { clearUserSyncPending("accentColor", reqSeq: accentSeq) }
        if aiConfig != nil { clearUserSyncPending("aiConfig", reqSeq: aiSeq) }
        if let updated = parseCloudUser(res.json["user"] as? [String: Any]) {
            cloudUser = updated
            persistCloudSessionCache()
        }
        return (true, "偏好已同步")
    }

    private func encodeAiMessagesForCloud() -> [[String: Any]] {
        let iso = ISO8601DateFormatter()
        let encoder = JSONEncoder()
        return messages.suffix(100).compactMap { msg in
            var obj: [String: Any] = [
                "id": msg.id.uuidString,
                "role": msg.isUser ? "user" : "assistant",
                "isUser": msg.isUser,
                "text": msg.text,
                "source": msg.source,
                "time": iso.string(from: msg.time)
            ]
            if !msg.cards.isEmpty,
               let cardData = try? encoder.encode(msg.cards),
               let cardArr = (try? JSONSerialization.jsonObject(with: cardData)) as? [[String: Any]] {
                obj["cards"] = cardArr
            }
            return obj
        }
    }

    private func decodeAiMessagesFromCloud(_ raw: [[String: Any]]) -> [ChatMessage] {
        let iso = ISO8601DateFormatter()
        let decoder = JSONDecoder()
        return raw.suffix(100).compactMap { item in
            guard let text = item["text"] as? String else { return nil }
            let idStr = (item["id"] as? String) ?? ""
            let uuid = UUID(uuidString: idStr) ?? UUID()
            let roleStr = (item["role"] as? String) ?? ""
            let isUser = (item["isUser"] as? Bool) ?? (roleStr == "user")
            let source = (item["source"] as? String) ?? (isUser ? "user" : "local")
            let timeStr = (item["time"] as? String) ?? ""
            let time = iso.date(from: timeStr) ?? Date()
            var cards: [AIChatCard] = []
            if let rawCards = item["cards"] as? [[String: Any]],
               JSONSerialization.isValidJSONObject(rawCards),
               let data = try? JSONSerialization.data(withJSONObject: rawCards),
               let decodedCards = try? decoder.decode([AIChatCard].self, from: data) {
                cards = decodedCards
            }
            return ChatMessage(id: uuid, isUser: isUser, text: text, cards: cards, source: source, pending: false, time: time)
        }
    }

    @discardableResult
    func cloudPullUserAiMessages(silent: Bool = true) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        if isUserSyncPending("aiMessages") {
            return (true, "skipped_pending_push")
        }
        let res = await cloudPost(action: "syncUserAiMessages", body: ["mode": "pull"])
        guard res.ok else { return (false, res.error) }
        if isUserSyncPending("aiMessages") {
            return (true, "skipped_pending_push")
        }
        if let raw = res.json["messages"] as? [[String: Any]] {
            let decoded = decodeAiMessagesFromCloud(raw)
            let prevSkip = skipAiMessagesCloudPush
            skipAiMessagesCloudPush = true
            messages = decoded
            saveAIMessages()
            skipAiMessagesCloudPush = prevSkip
        }
        return (true, "ok")
    }

    @discardableResult
    func cloudPushUserAiMessages(silent: Bool = true) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        let aiMsgSeq = userSyncSeq["aiMessages"] ?? 0
        let payload = encodeAiMessagesForCloud()
        let res = await cloudPost(action: "syncUserAiMessages", body: ["mode": "push", "messages": payload])
        if res.ok {
            clearUserSyncPending("aiMessages", reqSeq: aiMsgSeq)
        }
        return (res.ok, res.ok ? "ok" : res.error)
    }

    func scheduleUserAiMessagesPush() {
        guard !isBootstrapping, !skipAiMessagesCloudPush, isCloudSignedIn else { return }
        markUserSyncPending("aiMessages")
        userAiPushTask?.cancel()
        userAiPushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !Task.isCancelled else { return }
            _ = await self.cloudPushUserAiMessages(silent: true)
        }
    }
}
