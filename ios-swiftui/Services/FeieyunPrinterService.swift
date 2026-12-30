import Foundation
import CryptoKit

/// 飞鹅云标签打印纯函数服务（不依赖 ObservableObject / UI 状态，便于单元测试）
enum FeieyunPrinterService {
    static let cnNodeUrl = "https://api.feieyun.cn/Api/Open/"
    static let intlNodeUrl = "https://api.de.feieyun.com:443/Api/Open/"

    static func trimmed(_ printer: PrinterSettings) -> PrinterSettings {
        var copy = printer
        copy.apiUrl = printer.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.user = printer.user.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.ukey = printer.ukey.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.sn = printer.sn.trimmingCharacters(in: .whitespacesAndNewlines)
        return copy
    }

    static func defaultNodeUrl(region: String) -> String {
        region == "cn" ? cnNodeUrl : intlNodeUrl
    }

    static func resolveEndpointURL(for printer: PrinterSettings) -> URL? {
        let rawApiUrl = printer.apiUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetUrlStr = rawApiUrl.isEmpty ? defaultNodeUrl(region: printer.regionValue) : rawApiUrl
        guard let url = URL(string: targetUrlStr),
              url.scheme?.lowercased() == "https",
              !(url.host ?? "").isEmpty else {
            return nil
        }
        return url
    }

    static func signature(user: String, ukey: String, stime: String) -> String {
        let rawSig = user + ukey + stime
        return Insecure.SHA1.hash(data: Data(rawSig.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return (s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s)
            .replacingOccurrences(of: "%20", with: "+")
    }

    static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    static func buildLabelContent(payload: LabelPrintPayload, direction: Int) -> String {
        let safeTitle = xmlEscape(payload.title)
        let safeStorage = xmlEscape(payload.storage)
        let safeExpiry = xmlEscape(payload.expiryText)
        let safeOpened = xmlEscape(payload.openedText)
        let safeFooter = xmlEscape(String(payload.footerText.prefix(18)))

        let lines = [
            "<DIRECTION>\(direction)</DIRECTION>",
            "<TEXT x=\"16\" y=\"16\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">\(safeTitle)</TEXT>",
            "<TEXT x=\"16\" y=\"56\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">保存：\(safeStorage)</TEXT>",
            "<TEXT x=\"16\" y=\"92\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">到期：\(safeExpiry)</TEXT>",
            "<TEXT x=\"16\" y=\"128\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">开封：\(safeOpened)</TEXT>",
            "<TEXT x=\"16\" y=\"164\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">\(safeFooter)</TEXT>"
        ]
        return lines.joined(separator: "\n")
    }

    static func buildTestLabelContent(storeName: String, printer: PrinterSettings, now: String) -> String {
        let lines = [
            "<SIZE>\(printer.paperWidth),\(printer.paperHeight)</SIZE>",
            "<DIRECTION>\(printer.direction)</DIRECTION>",
            "<TEXT x=\"16\" y=\"16\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">Tea Space 测试贴</TEXT>",
            "<TEXT x=\"16\" y=\"56\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">门店：\(xmlEscape(storeName))</TEXT>",
            "<TEXT x=\"16\" y=\"92\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">时间：\(now)</TEXT>",
            "<TEXT x=\"16\" y=\"128\" font=\"12\" w=\"1\" h=\"1\" r=\"0\">规格：\(printer.paperWidth)x\(printer.paperHeight)mm</TEXT>"
        ]
        return lines.joined(separator: "\n")
    }

    static func buildFormBody(
        user: String,
        stime: String,
        sig: String,
        apiname: String,
        sn: String,
        content: String?,
        times: Int?
    ) -> String {
        var pairs: [(String, String)] = [
            ("user", user),
            ("stime", stime),
            ("sig", sig),
            ("apiname", apiname),
            ("sn", sn)
        ]
        if let content { pairs.append(("content", content)) }
        if let times { pairs.append(("times", String(times))) }
        return pairs
            .map { "\(formEncode($0.0))=\(formEncode($0.1))" }
            .joined(separator: "&")
    }

    static func parseResponse(
        _ data: Data,
        httpStatus: Int,
        apiname: String
    ) -> (ok: Bool, message: String) {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let ret = obj["ret"] as? Int {
            let msg = (obj["msg"] as? String) ?? ""
            let respData = (obj["data"] as? String) ?? ""
            return formatResult(ret: ret, msg: msg, respData: respData, apiname: apiname, isProxy: false)
        }
        let rawText = String(data: data, encoding: .utf8) ?? ""
        return (false, "接口响应异常（HTTP \(httpStatus)）：\(String(rawText.prefix(80)))")
    }

    static func formatResult(
        ret: Int,
        msg: String,
        respData: String,
        apiname: String,
        isProxy: Bool
    ) -> (ok: Bool, message: String) {
        if ret == 0 {
            if apiname == "Open_queryPrinterStatus" {
                return (true, respData.isEmpty ? "连接正常（返回 ok）" : "连接正常：\(respData)")
            }
            return (true, "已发送打印任务到飞鹅云")
        }
        let hint = isProxy ? "请检查 SN 与节点设置" : "请检查 USER/UKEY/SN 与 API 节点"
        return (false, "飞鹅云返回错误（ret=\(ret)）：\(msg.isEmpty ? hint : msg)")
    }
}
