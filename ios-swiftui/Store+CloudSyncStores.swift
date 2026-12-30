import Foundation
import CryptoKit


extension ShopStore {
    // MARK: - 多门店与品牌管理（V3）

    func cloudListMyStores() async -> (ok: Bool, message: String, stores: [CloudStoreInfo]) {
        guard isCloudSignedIn else { return (false, "请先登录", []) }
        let res = await cloudPost(action: "listMyStores")
        guard res.ok else { return (false, res.error, []) }
        let raw = (res.json["stores"] as? [[String: Any]]) ?? []
        let list = raw.compactMap { parseCloudStore($0) }
        cloudStores = list
        persistCloudSessionCache()
        return (true, "ok", list)
    }

    func cloudCreateStore(name: String) async -> (ok: Bool, message: String, store: CloudStoreInfo?) {
        guard isCloudBrandOwner else {
            return (false, "仅总账号可创建新门店", nil)
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (false, "请填写门店名称", nil) }
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "createStore", body: ["name": trimmed])
        guard res.ok else { return (false, res.error, nil) }
        let created = parseCloudStore(res.json["store"] as? [String: Any])
        _ = await cloudListMyStores()
        showToast("已创建门店「\(trimmed)」")
        return (true, "创建成功", created)
    }

    func cloudUpdateStoreStatus(storeId: String, status: String) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else {
            return (false, "仅总账号可停用或启用门店")
        }
        let res = await cloudPost(action: "updateStoreStatus", body: [
            "storeId": storeId,
            "status": status
        ])
        guard res.ok else { return (false, res.error) }
        _ = await cloudListMyStores()
        // 停用的若是服务端当前店，刷新会话让服务端落到其他可用店并完整切店
        if storeId == currentCloudStoreId || storeId == activeStoreId {
            _ = await cloudRefreshSession()
        }
        let msg = (status == "archived" || status == "disabled") ? "门店已停用" : "门店已启用"
        showToast(msg)
        return (true, msg)
    }

    func cloudSwitchStore(storeId: String, skipPendingPush: Bool = false) async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        let targetId = storeId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetId.isEmpty else { return (false, "请选择要切换的门店") }
        if targetId == cloudStore?.storeId && targetId == activeStoreId {
            return (true, "已在当前门店")
        }
        if !skipPendingPush && !isCloudReadOnly && cloudConfig.hasPendingPush {
            let pushRes = await cloudIncrementalPush(silent: true)
            if !pushRes.ok || pushRes.conflictCount > 0 {
                let msg = pushRes.conflictCount > 0
                    ? "当前门店存在 \(pushRes.conflictCount) 项同步冲突，已取消切店，请先处理冲突"
                    : "当前门店仍有未同步数据且推送失败，已取消切店：\(pushRes.message)"
                showToast(msg, isError: true)
                return (false, msg)
            }
        }
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "switchStore", body: ["storeId": targetId])
        guard res.ok else { return (false, res.error) }
        // 以服务端返回的当前店为准（目标店停用/删除时服务端可能落其他可用店）
        let serverStore = parseCloudStore(res.json["store"] as? [String: Any])
        let landedId = serverStore?.storeId ?? targetId
        switchToStoreSandbox(storeId: landedId, initializeEmpty: false)
        applySessionEnvelope(json: res.json)
        if let sid = cloudStore?.storeId, !sid.isEmpty {
            defaults.set(sid, forKey: Self.lastCloudStoreIdKey)
        }
        suppressCloudAutoPush = true
        if let s = cloudStore { state.account.storeName = s.name }
        state.account.role = Self.cloudRoleLabel(cloudConfig.role ?? cloudUser?.role ?? "")
        saveNow(triggerCloudPush: false)
        suppressCloudAutoPush = false
        _ = await cloudIncrementalPull(silent: true)
        showToast("已切换至「\(cloudStore?.name ?? landedId)」")
        return (true, "切换成功")
    }

    /// 门店改名：总账号可改任意店，店长仅本店（服务端校验）；storeId 必带
    func cloudUpdateStoreName(_ name: String, storeId: String? = nil) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner || hasCloudPermission("storeManage") else { return (false, "无权修改门店名称") }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (false, "门店名称不能为空") }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "缺少门店（STORE_REQUIRED）") }
        let res = await cloudPost(action: "updateStoreName", body: [
            "storeId": targetStoreId,
            "name": trimmed
        ])
        guard res.ok else { return (false, res.error) }
        if cloudStore?.storeId == targetStoreId, var s = cloudStore {
            s.name = trimmed
            cloudStore = s
        }
        if let idx = cloudStores.firstIndex(where: { $0.storeId == targetStoreId }) {
            cloudStores[idx].name = trimmed
        }
        persistCloudSessionCache()
        if targetStoreId == activeStoreId {
            suppressCloudAutoPush = true
            state.account.storeName = trimmed
            saveNow(triggerCloudPush: false)
            suppressCloudAutoPush = false
        }
        return (true, "门店名称已更新")
    }

    /// 品牌改名（仅总账号）
    func cloudRenameBrand(name: String) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else { return (false, "仅总账号可修改品牌名称") }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (false, "品牌名称不能为空") }
        let res = await cloudPost(action: "renameBrand", body: ["name": trimmed])
        guard res.ok else { return (false, res.error) }
        if var brand = cloudBrand {
            brand.name = trimmed
            cloudBrand = brand
        }
        var cfg = cloudConfig
        cfg.brandName = trimmed
        saveCloudConfig(cfg)
        persistCloudSessionCache()
        showToast("品牌名称已更新")
        return (true, "品牌名称已更新")
    }

    /// 软删除门店（仅总账号，需输入店名确认；30 天内可恢复，服务端校验）
    func cloudDeleteStore(storeId: String, confirmName: String) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else { return (false, "仅总账号可删除门店") }
        let res = await cloudPost(action: "deleteStore", body: [
            "storeId": storeId,
            "confirmName": confirmName.trimmingCharacters(in: .whitespacesAndNewlines)
        ])
        guard res.ok else { return (false, res.error) }
        cloudStores.removeAll { $0.storeId == storeId }
        persistCloudSessionCache()
        _ = await cloudListMyStores()
        if storeId == activeStoreId || storeId == currentCloudStoreId {
            _ = await cloudRefreshSession()
        }
        showToast("门店已删除，可在「已删除门店」中恢复")
        return (true, "门店已删除")
    }

    func cloudListDeletedStores() async -> (ok: Bool, message: String, stores: [CloudStoreInfo]) {
        guard isCloudBrandOwner else { return (false, "仅总账号可查看已删除门店", []) }
        let res = await cloudPost(action: "listDeletedStores")
        guard res.ok else { return (false, res.error, []) }
        let raw = (res.json["stores"] as? [[String: Any]])
            ?? (res.json["deletedStores"] as? [[String: Any]]) ?? []
        return (true, "ok", raw.compactMap { parseCloudStore($0) })
    }

    func cloudRestoreStore(storeId: String) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else { return (false, "仅总账号可恢复门店") }
        let res = await cloudPost(action: "restoreStore", body: ["storeId": storeId])
        guard res.ok else { return (false, res.error) }
        _ = await cloudListMyStores()
        showToast("门店已恢复")
        return (true, "门店已恢复")
    }

    /// 审计日志（仅总账号，分页）
    func cloudListAuditLogs(limit: Int = 50, offset: Int = 0) async -> (ok: Bool, message: String, logs: [CloudAuditLog], hasMore: Bool) {
        guard isCloudBrandOwner else { return (false, "仅总账号可查看审计日志", [], false) }
        let res = await cloudPost(action: "listAuditLogs", body: [
            "limit": limit,
            "offset": offset
        ])
        guard res.ok else { return (false, res.error, [], false) }
        let raw = (res.json["logs"] as? [[String: Any]])
            ?? (res.json["auditLogs"] as? [[String: Any]])
            ?? (res.json["items"] as? [[String: Any]]) ?? []
        let logs: [CloudAuditLog] = raw.enumerated().compactMap { idx, item in
            let detailText: String?
            if let d = item["detail"] as? String {
                detailText = d
            } else if let d = item["detail"] as? [String: Any],
                      JSONSerialization.isValidJSONObject(d),
                      let data = try? JSONSerialization.data(withJSONObject: d) {
                detailText = String(data: data, encoding: .utf8)
            } else {
                detailText = nil
            }
            return CloudAuditLog(
                id: (item["id"] as? String) ?? (item["_id"] as? String) ?? "audit_\(offset + idx)",
                actorName: (item["actorName"] as? String) ?? "未知操作人",
                action: (item["action"] as? String) ?? "",
                target: item["target"] as? String,
                storeId: item["storeId"] as? String,
                storeName: item["storeName"] as? String,
                detail: detailText,
                createdAt: item["createdAt"] as? String
            )
        }
        let hasMore = (res.json["hasMore"] as? Bool) ?? (logs.count >= limit)
        return (true, "ok", logs, hasMore)
    }

    /// 成员列表跟随指定店（默认当前店）：只含该店成员 + 总账号行
    func cloudListMembers(storeId: String? = nil) async -> (ok: Bool, message: String, members: [CloudMember]) {
        guard hasCloudPermission("memberManage") else { return (false, "无权查看成员列表", []) }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "缺少门店（STORE_REQUIRED）", []) }
        let res = await cloudPost(action: "listMembers", body: ["storeId": targetStoreId])
        guard res.ok else { return (false, res.error, []) }
        return (true, "ok", parseCloudMembers(res.json["members"] as? [[String: Any]], fallbackStoreId: targetStoreId))
    }

    func cloudListBrandMembers() async -> (ok: Bool, message: String, members: [CloudMember]) {
        guard isCloudBrandOwner else { return (false, "仅总账号可查看品牌全部成员", []) }
        let res = await cloudPost(action: "listBrandMembers")
        if res.ok {
            return (true, "ok", parseCloudMembers(res.json["members"] as? [[String: Any]]))
        }
        // 服务端若已下线 listBrandMembers，回退当前店成员（转移总账号候选）
        let fallback = await cloudListMembers()
        return fallback.ok ? fallback : (false, res.error, [])
    }

    private func parseCloudMembers(_ raw: [[String: Any]]?, fallbackStoreId: String? = nil) -> [CloudMember] {
        guard let raw else { return [] }
        let normalizedFallback = fallbackStoreId?.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.compactMap { item in
            guard let userId = item["userId"] as? String,
                  let username = item["username"] as? String else { return nil }
            var overrides: [String: Bool]? = nil
            var permList: [String]? = nil
            if let rawOv = item["permissions"] as? [String: Any], !rawOv.isEmpty {
                var parsed: [String: Bool] = [:]
                for (k, v) in rawOv {
                    if let b = v as? Bool {
                        parsed[k] = b
                    }
                }
                if !parsed.isEmpty { overrides = parsed }
            } else if let rawList = item["permissions"] as? [String], !rawList.isEmpty {
                permList = rawList
            }
            let rawStoreId = (item["storeId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedStoreId: String? = {
                if let s = rawStoreId, !s.isEmpty { return s }
                if let fb = normalizedFallback, !fb.isEmpty { return fb }
                return nil
            }()
            return CloudMember(
                userId: userId,
                username: username,
                displayName: (item["displayName"] as? String) ?? username,
                role: (item["role"] as? String) ?? "viewer",
                active: (item["active"] as? Bool) ?? true,
                scopeType: item["scopeType"] as? String,
                scopeId: item["scopeId"] as? String,
                storeId: resolvedStoreId,
                storeName: item["storeName"] as? String,
                permissionOverrides: overrides,
                permissionList: permList,
                accountActive: item["accountActive"] as? Bool,
                createdAt: item["createdAt"] as? String
            )
        }
    }

    func cloudCreateMember(
        username: String,
        password: String,
        displayName: String,
        role: String,
        storeId: String? = nil
    ) async -> (ok: Bool, message: String) {
        guard hasCloudPermission("memberManage") else { return (false, "无权新增成员") }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "请选择成员所属门店（STORE_REQUIRED）") }
        let body: [String: Any] = [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "displayName": displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            "role": role,
            "storeId": targetStoreId
        ]
        let res = await cloudPost(action: "createMember", body: body)
        return (res.ok, res.ok ? "已创建成员账号" : res.error)
    }

    /// 已有账号加店
    func cloudAddMembership(
        username: String,
        storeId: String? = nil,
        role: String,
        permissionOverrides: [String: Bool]? = nil
    ) async -> (ok: Bool, message: String) {
        guard hasCloudPermission("memberManage") else { return (false, "无权添加成员到门店") }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "请选择门店（STORE_REQUIRED）") }
        var body: [String: Any] = [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "storeId": targetStoreId,
            "role": role
        ]
        if let permissionOverrides, !permissionOverrides.isEmpty {
            body["permissions"] = permissionOverrides
        }
        let res = await cloudPost(action: "addMembership", body: body)
        return (res.ok, res.ok ? "已将账号加入门店" : res.error)
    }

    /// 改角色/权限/按店停用/改密：targetUserId + storeId 必带
    func cloudUpdateMember(
        userId: String,
        displayName: String? = nil,
        role: String? = nil,
        active: Bool? = nil,
        password: String? = nil,
        storeId: String? = nil,
        permissionOverrides: [String: Bool]? = nil
    ) async -> (ok: Bool, message: String) {
        guard hasCloudPermission("memberManage") else { return (false, "无权修改成员") }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "缺少门店（STORE_REQUIRED）") }
        var body: [String: Any] = [
            "targetUserId": userId,
            "userId": userId,
            "storeId": targetStoreId
        ]
        if let displayName { body["displayName"] = displayName }
        if let role { body["role"] = role }
        if let active { body["active"] = active }
        if let password, !password.isEmpty { body["password"] = password }
        if let permissionOverrides { body["permissions"] = permissionOverrides }
        let res = await cloudPost(action: "updateMember", body: body)
        return (res.ok, res.ok ? "已更新成员" : res.error)
    }

    /// 移出本店（只解除本店关系，不停用账号）
    func cloudRemoveMemberFromStore(userId: String, storeId: String? = nil) async -> (ok: Bool, message: String) {
        guard hasCloudPermission("memberManage") else { return (false, "无权移出成员") }
        let targetStoreId = resolveStoreId(storeId)
        guard !targetStoreId.isEmpty else { return (false, "缺少门店（STORE_REQUIRED）") }
        let res = await cloudPost(action: "removeMemberFromStore", body: [
            "userId": userId,
            "storeId": targetStoreId
        ])
        return (res.ok, res.ok ? "已移出本店" : res.error)
    }

    /// 调店：从 fromStoreId 移到 toStoreId（role 不传则服务端沿用/默认）
    func cloudTransferMemberStore(
        userId: String,
        fromStoreId: String? = nil,
        toStoreId: String,
        role: String? = nil
    ) async -> (ok: Bool, message: String) {
        guard hasCloudPermission("memberManage") else { return (false, "无权调动成员") }
        let fromId = resolveStoreId(fromStoreId)
        guard !fromId.isEmpty, !toStoreId.isEmpty else { return (false, "缺少门店（STORE_REQUIRED）") }
        var body: [String: Any] = [
            "userId": userId,
            "fromStoreId": fromId,
            "toStoreId": toStoreId
        ]
        if let role, !role.isEmpty { body["role"] = role }
        let res = await cloudPost(action: "transferMemberStore", body: body)
        return (res.ok, res.ok ? "已调店" : res.error)
    }

    /// 全局停用/启用账号（与按店停用、移出本店分开）
    func cloudDisableAccount(userId: String, active: Bool) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else { return (false, "仅总账号可停用或启用账号") }
        let res = await cloudPost(action: "disableAccount", body: [
            "userId": userId,
            "active": active
        ])
        return (res.ok, res.ok ? (active ? "账号已启用" : "账号已停用") : res.error)
    }

    func cloudTransferBrandOwner(targetUserId: String, password: String) async -> (ok: Bool, message: String) {
        guard isCloudBrandOwner else { return (false, "仅总账号可转移品牌所有权") }
        let target = targetUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return (false, "请选择接收总账号的成员") }
        guard !password.isEmpty else { return (false, "请输入当前账号密码确认身份") }
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        // 服务端读 toUserId（旧字段 targetUserId 服务端不认，已核对）
        let res = await cloudPost(action: "transferBrandOwner", body: [
            "toUserId": target,
            "password": password
        ])
        guard res.ok else { return (false, res.error) }
        _ = await cloudRefreshSession()
        showToast("已完成总账号转移")
        return (true, "转移成功")
    }

    func cloudDeleteAccount(mode: String, password: String, confirmBrandName: String = "") async -> (ok: Bool, message: String) {
        guard isCloudSignedIn else { return (false, "请先登录") }
        guard !password.isEmpty else { return (false, "请输入账号密码以确认注销") }
        var body: [String: Any] = [
            "mode": mode,
            "password": password
        ]
        if mode == "dissolveBrand" {
            body["confirmBrandName"] = confirmBrandName.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        cloudSyncBusy = true
        defer { cloudSyncBusy = false }
        let res = await cloudPost(action: "deleteAccount", body: body)
        guard res.ok else { return (false, res.error) }
        let prevStoreId = activeStoreId
        clearLocalCloudSessionState()
        offlineGuestMode = false
        cloudOfflineBanner = nil
        cloudAutoPushTask?.cancel()
        cloudAutoPushTask = nil
        userAiPushTask?.cancel()
        userAiPushTask = nil
        if mode == "dissolveBrand" && prevStoreId != "guest" {
            defaults.removeObject(forKey: cloudBaselineKey(for: prevStoreId))
            defaults.removeObject(forKey: cloudSyncMetaKey(for: prevStoreId))
            defaults.removeObject(forKey: aiChatStorageKey(for: prevStoreId))
            Self.writeBgData(nil, storeId: prevStoreId)
        }
        switchToStoreSandbox(storeId: "guest", initializeEmpty: false)
        state.account.loggedIn = false
        saveNow(triggerCloudPush: false)
        let msg = mode == "dissolveBrand" ? "品牌及账号已注销" : "个人账号已注销"
        showToast(msg)
        return (true, msg)
    }

}
