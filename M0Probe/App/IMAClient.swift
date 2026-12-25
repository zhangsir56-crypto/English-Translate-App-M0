import Foundation
import Security

enum IMAError: LocalizedError {
    case credentials, storage, invalid, notNote, uncertain, busy, duplicate, rejected(Int)

    var errorDescription: String? {
        switch self {
        case .credentials: return "请检查 ima Client ID 和 API Key。"
        case .storage: return "无法读写本机钥匙串，请解锁设备后重试。"
        case .notNote: return "所选条目不是可追加的笔记，请选择其他条目。"
        case .invalid: return "ima 返回的数据不完整或列表异常，请稍后核对。"
        case .uncertain: return "结果未明。请等待同步后重新核对，不要重复写入。"
        case .busy: return "已有写入正在处理，请稍后再试。"
        case .duplicate: return "此快照已写入，请勿重复提交。"
        case .rejected(let code):
            switch code {
            case 20004, 401: return "ima 授权无效，请重新连接。"
            case 20002, 110021, 429: return "请求过于频繁，请稍后重试。"
            case 210009, 413: return "笔记过大，请缩小导出范围。"
            case 210005, 210011, 210034, 110030, 403: return "无权操作，请选择自己的私人库和本人笔记。"
            default: return "ima 未接受请求（\(code)）。请检查目标、内容和权限。"
            }
        }
    }
}

enum IMAVault {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "M0Probe") + ".ima",
         kSecAttrAccount as String: account]
    }

    static func read(_ account: String) throws -> Data? {
        var request = query(account)
        request[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else { throw IMAError.storage }
        return data
    }

    static func save(_ data: Data?, as account: String) throws {
        let request = query(account)
        guard let data else {
            let status = SecItemDelete(request as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw IMAError.storage }
            return
        }
        let values: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(request as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(request.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw IMAError.storage }
    }
}

private final class IMANoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct IMATarget: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    var label: String { "\(name) · \(id.suffix(8))" }
}

@MainActor
struct IMAClient {
    typealias Object = [String: Any]
    let account: String
    let send: (URLRequest) async throws -> (Data, Int)

    init(account: String, key: String, transport: ((URLRequest) async throws -> (Data, Int))? = nil) throws {
        guard [account, key].allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (33...126).contains($0) } })
        else { throw IMAError.credentials }
        self.account = account
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        send = { input in
            var request = input
            request.setValue(account, forHTTPHeaderField: "ima-openapi-clientid")
            request.setValue(key, forHTTPHeaderField: "ima-openapi-apikey")
            if let transport { return try await transport(request) }
            let (data, response) = try await session.data(for: request, delegate: IMANoRedirect())
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    private func call(_ path: String, _ fields: Object) async throws -> Object {
        let url = URL(string: "https://ima.qq.com/openapi/" + path)!
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        let (bytes, status) = try await send(request)
        if [401, 403, 413, 429].contains(status) { throw IMAError.rejected(status) }
        guard status == 200, let root = try JSONSerialization.jsonObject(with: bytes) as? Object,
              let code = root["code"] as? Int else { throw IMAError.invalid }
        guard code == 0 else {
            if [20002, 20004, 110001, 110020, 110021, 110030, 210004, 210005, 210006,
                210009, 210011, 210034].contains(code) { throw IMAError.rejected(code) }
            throw IMAError.uncertain
        }
        guard let data = root["data"] as? Object else { throw IMAError.invalid }
        return data
    }

    private func required(_ key: String, in data: Object) throws -> String {
        guard let value = data[key] as? String, !value.isEmpty else { throw IMAError.invalid }
        return value
    }

    func libraries() async throws -> [IMATarget] {
        try await list(nil).map { row in
            IMATarget(id: try required("id", in: row), name: try required("name", in: row))
        }
    }

    private func list(_ library: String?, folder: String? = nil) async throws -> [Object] {
        let key = library == nil ? "addable_knowledge_base_list" : "knowledge_list"
        var rows: [Object] = [], cursor = ""
        var seen = Set<String>()
        while seen.insert(cursor).inserted {
            try Task.checkCancellation()
            var request: Object = ["cursor": cursor, "limit": 50]
            request["knowledge_base_id"] = library
            request["folder_id"] = folder
            let data = try await call("wiki/v1/get_" + key, request)
            guard let end = data["is_end"] as? Bool else { throw IMAError.invalid }
            if let page = data[key] as? [Object] { rows += page }
            else if data[key] != nil || !end { throw IMAError.invalid }
            if let folders = data["folder_list"] as? [Object] { rows += folders }
            if end { return rows }
            cursor = try required("next_cursor", in: data)
        }
        throw IMAError.invalid
    }

    func media(in library: String) async throws -> [IMATarget] {
        var result: [IMATarget] = []
        var queue = [library]
        var seen = Set<String>()
        var mediaIDs = Set<String>()
        var index = 0
        while index < queue.count {
            let folder = queue[index]
            index += 1
            guard seen.insert(folder).inserted else { continue }
            let entries = try await list(library, folder: folder == library ? nil : folder)
            for row in entries {
                if let id = row["folder_id"] as? String, !id.isEmpty, row["media_id"] == nil {
                    queue.append(id)
                    continue
                }
                if let type = row["media_type"] as? Int, type != 11 { continue }
                let id = try required("media_id", in: row)
                if mediaIDs.insert(id).inserted {
                    result.append(IMATarget(id: id, name: try required("title", in: row)))
                }
            }
        }
        return result
    }

    func noteID(_ media: String) async throws -> String? {
        let data = try await call("wiki/v1/get_media_info", ["media_id": media])
        guard data["media_type"] as? Int == 11 else { return nil }
        guard let info = data["notebook_ext_info"] as? Object else { throw IMAError.invalid }
        return try required("notebook_id", in: info)
    }

    func content(_ note: String) async throws -> String {
        let data = try await call("note/v1/get_doc_content", ["note_id": note, "target_content_format": 0])
        guard let text = data["content"] as? String else { throw IMAError.invalid }
        return text
    }

    func locate(_ marker: String) async throws -> String {
        let data = try await call("note/v1/search_note", ["search_type": 1, "query_info": ["content": marker],
                                                         "start": 0, "end": 20])
        guard let rows = data["search_note_infos"] as? [Object], rows.count == 1,
              data["is_end"] as? Bool == true, let info = rows[0]["note_book_info"] as? Object
        else { throw IMAError.uncertain }
        return try required("note_id", in: info)
    }

    func write(_ markdown: String, note: String?) async throws -> String {
        var fields: Object = ["content_format": 1, "content": markdown]
        fields["note_id"] = note
        let data = try await call(note == nil ? "note/v1/import_doc" : "note/v1/append_doc", fields)
        return try required("note_id", in: data)
    }

    func add(_ note: String, to library: String, title: String) async throws -> String {
        let data = try await call("wiki/v1/add_knowledge", ["media_type": 11, "title": title,
                                                           "knowledge_base_id": library, "note_info": ["content_id": note]])
        return try required("media_id", in: data)
    }
}
