import Foundation
import CryptoKit
import Observation
import Security
import SwiftData
import UIKit
import UserNotifications

@MainActor
@Observable
final class CloudTranscription {
    static let shared = CloudTranscription()
    private static let origin = URL(string: "https://114.55.58.31:8443")!
    private static let foreground: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 135
        return URLSession(configuration: config)
    }()
    private static let keychainQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.irvinbrooks.englishtranslate.transcription",
        kSecAttrAccount as String: "personal-backend"
    ]

    private(set) var messages: [UUID: String] = [:]
    private(set) var retryable: Set<UUID> = []
    private(set) var retryOffers: [UUID: RetryOffer] = [:]
    @ObservationIgnored private var refreshingLessons: Set<UUID> = []
    private var pausedPolling: Set<UUID> = []
    @ObservationIgnored private var starting: Set<String> = []

    func shouldPoll(_ lesson: Lesson) -> Bool {
        lesson.cloudMediaSHA256 != nil && !pausedPolling.contains(lesson.id)
    }

    func resumePolling(for lesson: Lesson? = nil) {
        if let lesson { pausedPolling.remove(lesson.id) }
        else { pausedPolling.removeAll() }
    }

    struct SelectionResult: Decodable, Sendable {
        let provider: String
        let translation: String
        let mode: String?

        var methodLabel: String {
            if provider == "youdao" { return "仅目标选区译文" }
            switch mode {
            case "context": return "上下文翻译"
            case "direct": return "选区直译"
            case "fallback": return "选区直译（上下文提取失败）"
            default: return "翻译方式未提供"
            }
        }
    }

    private struct SelectionKey: Hashable {
        let provider: String
        let before: String
        let text: String
        let after: String
        let account: SHA256.Digest
    }

    @ObservationIgnored private var selections: [SelectionKey: Task<SelectionResult, Error>] = [:]
    @ObservationIgnored private var recent: [SelectionKey: (date: Date, value: SelectionResult)] = [:]
    private let uploads: any TranscriptionUploading
    private let requestData: (URLRequest) async throws -> (Data, URLResponse)
    private let readCredential: (() throws -> String?)?

    private convenience init() {
        self.init(uploads: TranscriptionUpload.shared, requestData: { try await CloudTranscription.foreground.data(for: $0) })
    }

    init(
        uploads: any TranscriptionUploading,
        requestData: @escaping (URLRequest) async throws -> (Data, URLResponse),
        readCredential: (() throws -> String?)? = nil
    ) {
        self.uploads = uploads
        self.requestData = requestData
        self.readCredential = readCredential
    }

    enum RetryProvider: String, Decodable {
        case azure, youdao
    }

    struct RetryOffer: Decodable, Equatable {
        let number: Int
        let durationMs: Int
        let azureUsedMs: Int
        let azureQuotaMs: Int?
        let youdaoEnabled: Bool
    }

    private struct TaskStatus: Decodable {
        let state: String
        let provider: RetryProvider?
        let retry: RetryOffer?
    }

    enum Failure: LocalizedError {
        case bindingNeeded, keychain, invalidReply, oversized, mediaChanged, unavailable, translationQuota, http(Int)

        var errorDescription: String? {
            switch self {
            case .bindingNeeded: return "请先绑定转写设备。"
            case .keychain: return "暂时无法访问设备凭据。"
            case .invalidReply: return "服务器返回的任务或字幕无法校验。"
            case .oversized: return "直接云转写限 15 分钟和 15,000,000 字节。可继续在本地学习。"
            case .mediaChanged: return "课程音频已更改，请重新打开课程。"
            case .unavailable: return "此任务正在处理，请先查询现有任务。"
            case .translationQuota: return "本月中文翻译额度不足。"
            case .http(401): return "设备凭据或绑定码已失效。"
            case .http(409): return "转写额度不足或任务状态已经变化。"
            case .http(412): return "重转选项已变化，请查看当前任务。"
            case .http(let status): return "服务器请求失败（HTTP \(status)）。"
            }
        }
    }

    func credential() throws -> String? {
        if let readCredential { return try readCredential() }
        var query = Self.keychainQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data,
              let token = String(data: data, encoding: .utf8) else { throw Failure.keychain }
        return token
    }

    func hasCredential() -> Bool {
        (try? credential()) != nil
    }

    func setNotificationToken(_ hex: String) async throws {
        guard let token = try credential() else { throw Failure.bindingNeeded }
        _ = try await send(
            "/v1/devices/notifications", expected: 200, token: token, fields: ["token": hex]
        )
    }

    func bind(_ code: String) async throws {
        struct Binding: Decodable { let token: String }
        let cleanCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanCode.range(of: "^[A-Za-z0-9_-]{22}$", options: .regularExpression) != nil else {
            throw Failure.bindingNeeded
        }
        let (data, _) = try await send(
            "/v1/devices/bind", expected: 201, fields: ["code": cleanCode]
        )
        let token = try JSONDecoder().decode(Binding.self, from: data).token
        guard token.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil else {
            throw Failure.invalidReply
        }
        var item = Self.keychainQuery
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let updateStatus = SecItemUpdate(Self.keychainQuery as CFDictionary, [
                kSecValueData as String: Data(token.utf8),
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ] as CFDictionary)
            guard updateStatus == errSecSuccess else { throw Failure.keychain }
        } else if status != errSecSuccess {
            throw Failure.keychain
        }
    }

    private func existingTask(_ fingerprint: String, token: String) async throws -> String? {
        struct TaskReference: Decodable { let taskId: String }
        struct MissingTask: Decodable { let error: String }
        let (data, response) = try await send(
            "/v1/tasks/by-media/\(fingerprint)", expected: 200, token: token, allowMissing: true
        )
        if response.statusCode == 404 {
            guard try JSONDecoder().decode(MissingTask.self, from: data).error == "media_task_not_found"
            else { throw Failure.invalidReply }
            return nil
        }
        let id = try JSONDecoder().decode(TaskReference.self, from: data).taskId
        guard Self.isHex(id, digits: 32) else { throw Failure.invalidReply }
        return id
    }

    func start(_ lesson: Lesson, in context: ModelContext, bilingual: Bool) async throws {
        let continuing = lesson.cloudMediaSHA256 == lesson.mediaFingerprint && retryable.contains(lesson.id)
        guard lesson.transcriptData == nil, lesson.cloudTaskID == nil,
              lesson.cloudMediaSHA256 == nil || continuing else { throw Failure.unavailable }
        guard let token = try credential() else { throw Failure.bindingNeeded }
        guard let fingerprint = lesson.mediaFingerprint, Self.isHex(fingerprint, digits: 64),
              starting.insert(fingerprint).inserted else { throw Failure.unavailable }
        defer { starting.remove(fingerprint) }
        let wantsChinese = continuing ? lesson.cloudBilingual == true : bilingual
        let taskID = try await existingTask(fingerprint, token: token)
        let active = await uploads.contains(fingerprint)
        try Task.checkCancellation()
        guard lesson.modelContext != nil, !lesson.isDeleted, lesson.mediaFingerprint == fingerprint,
              lesson.cloudTaskID == nil, lesson.transcriptData == nil, try credential() == token else {
            throw Failure.unavailable
        }
        if taskID == nil && !active {
            try enqueueUpload(lesson, in: context, wantsChinese: wantsChinese)
            return
        }
        lesson.cloudMediaSHA256 = fingerprint
        lesson.cloudTaskID = taskID
        lesson.cloudBilingual = wantsChinese
        try save(context)
        retryable.remove(lesson.id)
        resumePolling(for: lesson)
        messages[lesson.id] = active ? "正在等待上传完成" : "正在恢复已有云端任务"
    }

    func restart(_ lesson: Lesson, in context: ModelContext, offer: RetryOffer, provider: RetryProvider) throws {
        guard let currentOffer = retryOffers[lesson.id],
              currentOffer.number == offer.number, lesson.transcriptData == nil,
              let taskID = lesson.cloudTaskID, Self.isHex(taskID, digits: 32),
              lesson.cloudMediaSHA256 == lesson.mediaFingerprint,
              provider == .youdao ? currentOffer.youdaoEnabled : currentOffer.azureQuotaMs != nil
        else { throw Failure.unavailable }
        try enqueueUpload(lesson, in: context, wantsChinese: lesson.cloudBilingual == true,
                          retry: (taskID, offer.number, provider))
    }

    private func enqueueUpload(
        _ lesson: Lesson, in context: ModelContext, wantsChinese: Bool,
        retry: (taskID: String, number: Int, provider: RetryProvider)? = nil
    ) throws {
        guard let token = try credential() else { throw Failure.bindingNeeded }
        guard let path = lesson.mediaPath, let fingerprint = lesson.mediaFingerprint,
              Self.isHex(fingerprint, digits: 64), lesson.modelContext != nil, !lesson.isDeleted else {
            throw Failure.mediaChanged
        }
        let file = LessonFiles.url(path)
        guard lesson.duration.isFinite, lesson.duration > 0, lesson.duration <= 900,
              let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              0 < size, size <= 15_000_000 else { throw Failure.oversized }
        let type: String
        switch file.pathExtension.lowercased() {
        case "mp3": type = "audio/mpeg"
        case "mp4": type = "video/mp4"
        default: throw Failure.mediaChanged
        }

        let lessonID = lesson.id
        let requestPath = retry.map { "/v1/tasks/\($0.taskID)/retry" } ?? "/v1/tasks"
        var request = Self.request(requestPath, method: "POST", token: token)
        if let retry {
            request.setValue(retry.provider.rawValue, forHTTPHeaderField: "X-Retry-Provider")
            request.setValue(String(retry.number), forHTTPHeaderField: "X-Retry-Number")
        }
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        request.setValue(fingerprint, forHTTPHeaderField: "X-Media-SHA256")
        if wantsChinese { request.setValue("en-zh", forHTTPHeaderField: "X-Subtitle-Language") }
        lesson.cloudMediaSHA256 = fingerprint
        lesson.cloudBilingual = wantsChinese
        try save(context)
        retryable.remove(lessonID)
        retryOffers.removeValue(forKey: lessonID)
        messages[lessonID] = retry == nil ? "等待系统上传" : "等待系统上传整段音频"
        resumePolling(for: lesson)
        uploads.enqueue(request, file: file, fingerprint: fingerprint)
    }

    enum SelectionFailure: LocalizedError {
        case tooLong, missing, busy, disabled, network

        var errorDescription: String? {
            switch self {
            case .tooLong: return "选文和上下文过长，请缩小选区。"
            case .missing: return "本次未能取得可靠的目标译文，请核对选区。"
            case .busy: return "翻译请求较多，请稍后手动重试。"
            case .disabled: return "该翻译服务尚未启用。"
            case .network: return "翻译服务暂不可用，请稍后手动重试。"
            }
        }
    }

    enum SpeechFailure: String, LocalizedError {
        case unsupported = "请选取 100 字符以内的英文。"
        case disabled = "服务器暂未启用美式合成朗读。"
        case quota = "本月合成语音额度不足。"
        case busy = "朗读服务繁忙，请稍后重试。"
        case network = "无法连接朗读服务，请检查网络。"
        case upstream = "Azure 暂时无法合成，请稍后重试。"
        case invalid = "返回的音频无效，请重试。"

        var errorDescription: String? { rawValue }
    }

    func pronunciation(_ text: String) async throws -> Data {
        guard QueryAudio.accepts(text) else { throw SpeechFailure.unsupported }
        guard let token = try credential() else { throw Failure.bindingNeeded }
        let result: (Data, HTTPURLResponse)
        do {
            result = try await send("/v1/pronunciation", expected: 200, token: token, fields: ["text": text])
        } catch Failure.http(401) { throw Failure.bindingNeeded }
        catch Failure.http(409) { throw SpeechFailure.quota }
        catch Failure.http(429) { throw SpeechFailure.busy }
        catch Failure.http(404), Failure.http(503) { throw SpeechFailure.disabled }
        catch Failure.http(502) { throw SpeechFailure.upstream }
        catch { throw SpeechFailure.network }
        guard try credential() == token else { throw Failure.bindingNeeded }
        let (data, response) = result
        guard response.mimeType == "audio/wav", (45...1_440_100).contains(data.count),
              data.starts(with: "RIFF".utf8), data[8..<12].elementsEqual("WAVE".utf8) else {
            throw SpeechFailure.invalid
        }
        return data
    }

    func dictionary(_ text: String, translation: String? = nil) async throws -> DictionaryReply {
        guard let token = try credential() else { throw Failure.bindingNeeded }
        var fields = ["text": text]
        if let translation { fields["translation"] = translation }
        guard fields.values.allSatisfy({ $0.utf16.count <= 100 }) else { throw SelectionFailure.tooLong }
        let data: Data
        do {
            data = try await send("/v1/dictionary", expected: 200, token: token, fields: fields).0
        } catch Failure.http(401) { throw Failure.bindingNeeded }
        catch Failure.http(409) { throw Failure.translationQuota }
        catch Failure.http(413) { throw SelectionFailure.tooLong }
        catch Failure.http(429) { throw SelectionFailure.busy }
        catch Failure.http(404), Failure.http(503) { throw SelectionFailure.disabled }
        catch { throw SelectionFailure.network }
        guard try credential() == token else { throw Failure.bindingNeeded }
        guard let reply = try? JSONDecoder().decode(DictionaryReply.self, from: data),
              reply.valid(forExamples: translation != nil) else { throw Failure.invalidReply }
        return reply
    }

    func translateSelection(_ selection: QuerySelection, provider: String) async throws -> SelectionResult {
        guard let token = try credential() else { throw Failure.bindingNeeded }
        let direct = provider == "youdao"
        let key = SelectionKey(provider: provider, before: direct ? "" : selection.before, text: selection.text,
                               after: direct ? "" : selection.after, account: SHA256.hash(data: Data(token.utf8)))
        guard key.before.utf16.count + key.text.utf16.count + key.after.utf16.count <= 4096
        else { throw SelectionFailure.tooLong }
        if let hit = recent[key], Date().timeIntervalSince(hit.date) < 300 { return hit.value }
        if let pending = selections[key] { return try await pending.value }
        let task = Task { @MainActor () async throws -> SelectionResult in
            let fields = ["provider": provider, "before": key.before, "text": key.text, "after": key.after]
            let data: Data
            do {
                data = try await self.send("/v1/selection-translations", expected: 200, token: token, fields: fields).0
            } catch Failure.http(409) { throw Failure.translationQuota }
            catch Failure.http(413) { throw SelectionFailure.tooLong }
            catch Failure.http(422) { throw SelectionFailure.missing }
            catch Failure.http(429) { throw SelectionFailure.busy }
            catch Failure.http(503) { throw SelectionFailure.disabled }
            catch Failure.http(401) { throw Failure.bindingNeeded }
            catch { throw SelectionFailure.network }
            guard let reply = try? JSONDecoder().decode(SelectionResult.self, from: data), reply.provider == provider,
                  !reply.translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw SelectionFailure.missing }
            guard try self.credential() == token else { throw Failure.bindingNeeded }
            return reply
        }
        selections[key] = task
        defer { selections[key] = nil }
        let value = try await task.value
        if provider == "azure" {
            if recent.count >= 32 { recent.removeAll(keepingCapacity: true) }
            recent[key] = (Date(), value)
        }
        return value
    }

    func supplement(_ lesson: Lesson, in context: ModelContext) async throws {
        guard let token = try credential() else { throw Failure.bindingNeeded }
        guard lesson.modelContext != nil, !lesson.isDeleted, lesson.cloudMediaSHA256 == nil,
              let fingerprint = lesson.mediaFingerprint, Self.isHex(fingerprint, digits: 64),
              let english = lesson.transcriptData else { throw Failure.unavailable }
        let duration = lesson.duration
        let milliseconds = (duration * 1000).rounded(.up)
        guard milliseconds > 0 && milliseconds < 1_000_000_000_000_000 else { throw Failure.mediaChanged }
        let original = try SavedTranscript.decode(english, fingerprint: fingerprint, duration: duration)
        guard original.allSatisfy({ $0.translation == nil }) else { throw Failure.unavailable }

        var request = Self.request("/v1/translations", method: "POST", token: token)
        request.timeoutInterval = 125
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(fingerprint, forHTTPHeaderField: "X-Media-SHA256")
        request.setValue(String(Int(milliseconds)), forHTTPHeaderField: "X-Media-Duration-Ms")
        request.httpBody = english
        let downloaded: (Data, HTTPURLResponse)
        do {
            downloaded = try await send(request, expected: 200)
        } catch Failure.http(409) {
            throw Failure.translationQuota
        }
        let (data, response) = downloaded
        guard !Task.isCancelled, lesson.modelContext != nil, !lesson.isDeleted,
              lesson.mediaFingerprint == fingerprint, lesson.transcriptData == english,
              lesson.cloudMediaSHA256 == nil else { throw Failure.mediaChanged }
        _ = try Self.validateResult(data, digest: response.value(forHTTPHeaderField: "X-Result-SHA256"),
                                    fingerprint: fingerprint, duration: duration)
        let bilingual = try SavedTranscript.decode(data, fingerprint: fingerprint, duration: duration)
        let sameTimeline = original.count == bilingual.count && zip(original, bilingual).allSatisfy { pair in
            let (source, translated) = pair
            return source.start == translated.start && source.end == translated.end &&
                source.text == translated.text && translated.translation != nil
        }
        guard sameTimeline else { throw Failure.invalidReply }
        lesson.transcriptData = data
        try save(context)
        messages[lesson.id] = "双语字幕已保存"
    }

    func refresh(_ lesson: Lesson, in context: ModelContext) async {
        guard lesson.modelContext != nil, !lesson.isDeleted, let fingerprint = lesson.cloudMediaSHA256 else { return }
        let lessonID = lesson.id
        guard refreshingLessons.insert(lessonID).inserted else { return }
        defer { refreshingLessons.remove(lessonID) }
        do {
            try ensureCurrent(lesson, fingerprint: fingerprint)
            guard let token = try credential() else { throw Failure.bindingNeeded }

            let taskID: String
            if let savedID = lesson.cloudTaskID {
                taskID = savedID
            } else {
                let existing = try await existingTask(fingerprint, token: token)
                try ensureCurrent(lesson, fingerprint: fingerprint)
                guard let existing else {
                    let active = await uploads.contains(fingerprint)
                    try ensureCurrent(lesson, fingerprint: fingerprint)
                    if active {
                        retryable.remove(lessonID)
                        messages[lessonID] = "正在等待上传完成"
                    } else {
                        pausedPolling.insert(lessonID)
                        retryable.insert(lessonID)
                        if let status = uploads.rejection(fingerprint) {
                            messages[lessonID] = "上传未接收。\(Failure.http(status).localizedDescription)"
                        } else {
                            messages[lessonID] = "待核对：还没有找到云端任务，可手动继续上传。"
                        }
                    }
                    return
                }
                taskID = existing
                lesson.cloudTaskID = taskID
                try save(context)
            }
            retryable.remove(lessonID)
            guard Self.isHex(taskID, digits: 32) else { throw Failure.invalidReply }
            let path = "/v1/tasks/\(taskID)"

            if lesson.cloudReceiptSHA256 == nil {
                let (data, _) = try await send(path, expected: 200, token: token)
                try ensureCurrent(lesson, fingerprint: fingerprint)
                let status = try JSONDecoder().decode(TaskStatus.self, from: data)
                if ["unknown", "quota_review", "delivered", "expired"].contains(status.state) {
                    pausedPolling.insert(lessonID)
                }
                if status.state != "interrupted" { retryOffers.removeValue(forKey: lessonID) }
                switch status.state {
                case "queued": messages[lessonID] = "云端排队中"; return
                case "running", "polling":
                    messages[lessonID] = status.provider == .youdao ? "有道整集转写中" : "Azure 英文转写中"
                    return
                case "interrupted":
                    let uploading = await uploads.contains(fingerprint)
                    try ensureCurrent(lesson, fingerprint: fingerprint)
                    if uploading {
                        messages[lessonID] = "正在上传整段音频"
                        return
                    }
                    guard let offer = status.retry, offer.number >= 0, offer.durationMs > 0,
                          offer.azureUsedMs >= 0, lesson.transcriptData == nil else { throw Failure.invalidReply }
                    pausedPolling.insert(lessonID)
                    retryOffers[lessonID] = offer
                    if let rejection = uploads.rejection(fingerprint) {
                        messages[lessonID] = rejection == 409 ? "本月转写额度不足。" :
                            "重转上传未接收。\(Failure.http(rejection).localizedDescription)"
                    } else {
                        messages[lessonID] = "Azure 转写已中断。可选择重转方式。"
                    }
                    return
                case "unknown": messages[lessonID] = "待核对：服务端未确认完整结果。"; return
                case "quota_review": messages[lessonID] = "任务需要复核转写额度。"; return
                case "delivered", "expired":
                    messages[lessonID] = "该云端结果已领取或过期。"
                    return
                case "ready": break
                default: throw Failure.invalidReply
                }
                guard lesson.transcriptData == nil else {
                    pausedPolling.insert(lessonID)
                    messages[lessonID] = "本地已有字幕，云端结果等待处理。"
                    return
                }
                let (result, response) = try await send(path + "/result", expected: 200, token: token)
                try ensureCurrent(lesson, fingerprint: fingerprint)
                guard lesson.transcriptData == nil else { return }
                let digest = try Self.validateResult(
                    result, digest: response.value(forHTTPHeaderField: "X-Result-SHA256"),
                    fingerprint: fingerprint, duration: lesson.duration
                )
                lesson.transcriptData = result
                lesson.lastCloudTaskID = taskID
                lesson.cloudReceiptSHA256 = digest
                try save(context)
            }

            if let digest = lesson.cloudReceiptSHA256 {
                _ = try await send(path + "/receipt", expected: 200, token: token, fields: ["sha256": digest])
                try ensureCurrent(lesson, fingerprint: fingerprint)
                let wantedChinese = lesson.cloudBilingual == true
                let hasChinese = lesson.transcriptData.flatMap {
                    try? SavedTranscript.decode($0, fingerprint: fingerprint, duration: lesson.duration).first?.translation
                } != nil
                lesson.cloudReceiptSHA256 = nil
                lesson.cloudTaskID = nil
                lesson.cloudMediaSHA256 = nil
                lesson.cloudBilingual = nil
                try save(context)
                uploads.clearRejection(fingerprint)
                if hasChinese {
                    messages[lessonID] = "双语字幕已保存"
                } else if wantedChinese {
                    messages[lessonID] = "英文已保存，暂未生成中文。可在关联文件菜单补译。"
                } else {
                    messages[lessonID] = "英文字幕已保存"
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, lesson.modelContext != nil, !lesson.isDeleted else { return }
            if lesson.cloudTaskID == nil { retryable.remove(lessonID) }
            retryOffers.removeValue(forKey: lessonID)
            messages[lessonID] = "待核对：\(error.localizedDescription)"
        }
    }

    private func ensureCurrent(_ lesson: Lesson, fingerprint: String) throws {
        guard !Task.isCancelled, lesson.modelContext != nil, !lesson.isDeleted,
              Self.isHex(fingerprint, digits: 64), lesson.mediaFingerprint == fingerprint,
              lesson.cloudMediaSHA256 == fingerprint else { throw CancellationError() }
    }

    private func save(_ context: ModelContext) throws {
        do { try context.save() }
        catch {
            context.rollback()
            throw error
        }
    }

    static func validateResult(_ data: Data, digest: String?, fingerprint: String, duration: Double) throws -> String {
        // The receipt identifies the exact bytes committed with the course.
        guard data.count <= SavedTranscript.maximumBytes, let digest,
              digest == SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() else {
            throw Failure.invalidReply
        }
        _ = try SavedTranscript.decode(data, fingerprint: fingerprint, duration: duration)
        return digest
    }

    nonisolated static func isHex(_ value: String, digits: Int) -> Bool {
        value.utf8.count == digits &&
            value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func request(_ path: String, method: String, token: String?) -> URLRequest {
        let url = URL(string: path, relativeTo: origin)!.absoluteURL
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        return request
    }

    private func send(
        _ path: String, expected: Int, token: String? = nil, fields: [String: String]? = nil,
        allowMissing: Bool = false
    ) async throws -> (Data, HTTPURLResponse) {
        var request = Self.request(path, method: fields == nil ? "GET" : "POST", token: token)
        if let fields {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(fields)
        }
        return try await send(request, expected: expected, allowMissing: allowMissing)
    }

    private func send(
        _ request: URLRequest, expected: Int, allowMissing: Bool = false
    ) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await requestData(request)
        guard let response = response as? HTTPURLResponse else { throw Failure.invalidReply }
        guard response.statusCode == expected || (allowMissing && response.statusCode == 404) else {
            throw Failure.http(response.statusCode)
        }
        return (data, response)
    }
}

@MainActor
protocol TranscriptionUploading {
    func enqueue(_ request: URLRequest, file: URL, fingerprint: String)
    func contains(_ fingerprint: String) async -> Bool
    func rejection(_ fingerprint: String) -> Int?
    func clearRejection(_ fingerprint: String)
}

@MainActor
final class TranscriptionUpload: NSObject, URLSessionTaskDelegate, TranscriptionUploading {
    static let shared = TranscriptionUpload()
    static let identifier = "com.irvinbrooks.englishtranslate.transcription-upload"
    private var backgroundCompletion: (() -> Void)?
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.allowsCellularAccess = true
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    func restore(_ completion: (() -> Void)? = nil) {
        if let completion { backgroundCompletion = completion }
        _ = session
    }

    func enqueue(_ request: URLRequest, file: URL, fingerprint: String) {
        clearRejection(fingerprint)
        let task = session.uploadTask(with: request, fromFile: file)
        task.taskDescription = fingerprint
        task.resume()
    }

    func contains(_ fingerprint: String) async -> Bool {
        let tasks = await session.allTasks
        return tasks.contains {
            $0.state != .completed &&
                ($0.taskDescription ?? $0.originalRequest?.value(forHTTPHeaderField: "X-Media-SHA256")) == fingerprint
        }
    }

    func rejection(_ fingerprint: String) -> Int? {
        let status = UserDefaults.standard.integer(forKey: "transcription.failed." + fingerprint)
        return status == 0 ? nil : status
    }

    func clearRejection(_ fingerprint: String) {
        UserDefaults.standard.removeObject(forKey: "transcription.failed." + fingerprint)
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard error == nil, let response = task.response as? HTTPURLResponse,
              [400, 401, 404, 408, 409, 412, 413, 415, 422, 503].contains(response.statusCode),
              let fingerprint = task.taskDescription ?? task.originalRequest?.value(forHTTPHeaderField: "X-Media-SHA256")
        else { return }
        UserDefaults.standard.set(response.statusCode, forKey: "transcription.failed." + fingerprint)
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            let completion = self.backgroundCompletion
            self.backgroundCompletion = nil
            completion?()
        }
    }
}

@MainActor
final class TranscriptionAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        TranscriptionUpload.shared.restore()
        UNUserNotificationCenter.current().delegate = TranscriptionNotifications.shared
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        Task { await TranscriptionNotifications.shared.register(token) }
    }

    func application(
        _ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        if identifier == TranscriptionUpload.identifier { TranscriptionUpload.shared.restore(completionHandler) }
        else { completionHandler() }
    }
}

