import Foundation

// MARK: - 飞鹅云标签打印（SHA-1 签名 + 严格表单编码）

extension ShopStore {

    func bindFeiePrinter(sn: String, key: String, region: String) async -> (ok: Bool, message: String, alreadyBound: Bool) {
        guard isCloudSignedIn else {
            return (false, "请先登录门店账号后再绑定打印机", false)
        }
        guard hasCloudPermission("printerBind") else {
            return (false, "无绑定或修改打印机权限", false)
        }
        let cleanSn = sn.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRegion = (region == "intl") ? "intl" : "cn"
        guard !cleanSn.isEmpty else {
            return (false, "请填写打印机编号（SN）", false)
        }
        guard !cleanKey.isEmpty else {
            return (false, "请填写打印机识别码（KEY）", false)
        }
        let res = await cloudPost(action: "bindPrinter", body: [
            "sn": cleanSn,
            "key": cleanKey,
            "region": cleanRegion
        ])
        guard res.ok else {
            return (false, res.error, false)
        }
        let alreadyBound = (res.json["alreadyBound"] as? Bool) ?? false
        state.settings.printer.sn = cleanSn
        state.settings.printer.region = cleanRegion
        state.settings.printer.enabled = true
        saveNow()
        let msg = (res.json["message"] as? String) ?? (alreadyBound ? "打印机已绑定" : "打印机绑定成功")
        return (true, msg, alreadyBound)
    }

    func queryPrinterStatus() async -> (ok: Bool, message: String) {
        let p = FeieyunPrinterService.trimmed(state.settings.printer)
        guard p.canPrint(cloudSignedIn: isCloudSignedIn) else {
            return (false, p.isConfigured ? "请先登录门店账号后通过云端使用打印机" : "请先填写打印机编号（SN）")
        }
        return await sendFeieyun(apiname: "Open_queryPrinterStatus", sn: p.sn, content: nil, times: nil, printer: p)
    }

    @discardableResult
    func printLabel(_ payload: LabelPrintPayload, copies: Int? = nil, showToast shouldShowToast: Bool = true) async -> (ok: Bool, message: String) {
        let printer = FeieyunPrinterService.trimmed(state.settings.printer)
        guard printer.canPrint(cloudSignedIn: isCloudSignedIn) else {
            let msg = printer.isConfigured
                ? "请先登录门店账号后通过云端使用打印机"
                : "请先在「我的 → 飞鹅云标签打印」绑定打印机 SN"
            if shouldShowToast { showToast(msg, isError: true) }
            return (false, msg)
        }
        let content = FeieyunPrinterService.buildLabelContent(payload: payload, direction: printer.direction)
        let times = max(1, copies ?? payload.defaultCopies)
        let result = await sendFeieyun(
            apiname: "Open_printLabelMsg",
            sn: printer.sn,
            content: content,
            times: times,
            printer: printer
        )
        if shouldShowToast {
            showToast(result.ok ? "已发送打印任务（\(times) 份）" : result.message, isError: !result.ok)
        }
        return result
    }

    @discardableResult
    func printBatchLabel(_ batch: ExpiryBatch, copiesOverride: Int? = nil, showToast shouldShowToast: Bool = true) async -> (ok: Bool, message: String) {
        let payload = LabelPrintPayload.from(
            batch: batch,
            warnMinutes: state.settings.expiryWarningMinutes,
            storeName: state.account.storeName,
            copies: copiesOverride ?? state.settings.printer.copies
        )
        return await printLabel(payload, copies: copiesOverride, showToast: shouldShowToast)
    }

    @discardableResult
    func printTestLabel() async -> (ok: Bool, message: String) {
        let printer = FeieyunPrinterService.trimmed(state.settings.printer)
        guard printer.canPrint(cloudSignedIn: isCloudSignedIn) else {
            let msg = printer.isConfigured ? "请先登录门店账号后通过云端使用打印机" : "请先填写打印机编号（SN）"
            showToast(msg, isError: true)
            return (false, msg)
        }
        let content = FeieyunPrinterService.buildTestLabelContent(
            storeName: state.account.storeName,
            printer: printer,
            now: DateHelper.formatDateTime(Date())
        )
        let result = await sendFeieyun(
            apiname: "Open_printLabelMsg",
            sn: printer.sn,
            content: content,
            times: 1,
            printer: printer
        )
        showToast(result.message, isError: !result.ok)
        return result
    }

    private func sendFeieyun(
        apiname: String,
        sn: String,
        content: String?,
        times: Int?,
        printer: PrinterSettings
    ) async -> (ok: Bool, message: String) {
        let hasDirectCreds = !printer.user.isEmpty && !printer.ukey.isEmpty
        if isCloudSignedIn {
            var body: [String: Any] = [
                "region": printer.regionValue,
                "apiname": apiname,
                "sn": sn
            ]
            if let content { body["content"] = content }
            if let times { body["times"] = times }
            let res = await cloudPost(action: "feieProxy", body: body)
            if res.ok {
                let dataObj = (res.json["data"] as? [String: Any]) ?? res.json
                return FeieyunPrinterService.formatResult(
                    ret: (dataObj["ret"] as? Int) ?? 0,
                    msg: (dataObj["msg"] as? String) ?? "",
                    respData: (dataObj["data"] as? String) ?? "",
                    apiname: apiname,
                    isProxy: true
                )
            }
            if !hasDirectCreds {
                return (false, res.error)
            }
        }
        guard hasDirectCreds else {
            return (false, "请先登录门店账号后通过云端使用打印机")
        }
        guard let url = FeieyunPrinterService.resolveEndpointURL(for: printer) else {
            return (false, "打印机 API 地址必须为有效的 https:// 地址")
        }
        let stime = String(Int(Date().timeIntervalSince1970))
        let sig = FeieyunPrinterService.signature(user: printer.user, ukey: printer.ukey, stime: stime)
        let formBody = FeieyunPrinterService.buildFormBody(
            user: printer.user,
            stime: stime,
            sig: sig,
            apiname: apiname,
            sn: sn,
            content: content,
            times: times
        )

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = formBody.data(using: .utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let httpStatus = (response as? HTTPURLResponse)?.statusCode ?? 0
            return FeieyunPrinterService.parseResponse(data, httpStatus: httpStatus, apiname: apiname)
        } catch {
            return (false, "网络请求失败：\(error.localizedDescription)")
        }
    }
}
