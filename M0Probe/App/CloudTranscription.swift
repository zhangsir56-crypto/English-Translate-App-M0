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
    private static let foreground = URLSession(configuration: .ephemeral)
    private static let keychainQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.irvinbrooks.englishtranslate.transcription",
        kSecAttrAccount as String: "personal-backend"
    ]

    private(set) var messages: [UUID: String] = [:]
    private(set) var retryable: Set<UUID> = []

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
            case .http(let status): return "服务器请求失败（HTTP \(status)）。"
            }
        }
    }

    func credential() throws -> String? {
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
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw Failure.keychain }
    }

    func start(_ lesson: Lesson, in context: ModelContext, bilingual: Bool) throws {
        guard let token = try credential() else { throw Failure.bindingNeeded }
        guard let path = lesson.mediaPath, let fingerprint = lesson.mediaFingerprint,
              Self.isHex(fingerprint, digits: 64), lesson.modelContext != nil, !lesson.isDeleted else {
            throw Failure.mediaChanged
        }
        let continuing = lesson.cloudMediaSHA256 == fingerprint && retryable.contains(lesson.id)
        guard lesson.transcriptData == nil, lesson.cloudTaskID == nil,
              lesson.cloudMediaSHA256 == nil || continuing else { throw Failure.unavailable }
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
        var request = Self.request("/v1/tasks", method: "POST", token: token)
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        request.setValue(fingerprint, forHTTPHeaderField: "X-Media-SHA256")
        let wantsChinese = continuing ? lesson.cloudBilingual == true : bilingual
        if wantsChinese { request.setValue("en-zh", forHTTPHeaderField: "X-Subtitle-Language") }
        lesson.cloudMediaSHA256 = fingerprint
        lesson.cloudBilingual = wantsChinese
        try save(context)
        retryable.remove(lessonID)
        messages[lessonID] = "等待系统上传"
        TranscriptionUpload.shared.enqueue(request, file: file, fingerprint: fingerprint)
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
        do {
            try ensureCurrent(lesson, fingerprint: fingerprint)
            guard let token = try credential() else { throw Failure.bindingNeeded }

            let taskID: String
            if let savedID = lesson.cloudTaskID {
                taskID = savedID
            } else {
                struct TaskReference: Decodable { let taskId: String }
                let (data, response) = try await send(
                    "/v1/tasks/by-media/\(fingerprint)", expected: 200, token: token, allowMissing: true
                )
                try ensureCurrent(lesson, fingerprint: fingerprint)
                if response.statusCode == 404 {
                    struct MissingTask: Decodable { let error: String }
                    guard try JSONDecoder().decode(MissingTask.self, from: data).error == "media_task_not_found" else {
                        throw Failure.invalidReply
                    }
                    let active = await TranscriptionUpload.shared.contains(fingerprint)
                    try ensureCurrent(lesson, fingerprint: fingerprint)
                    if active {
                        retryable.remove(lessonID)
                        messages[lessonID] = "正在等待上传完成"
                    } else {
                        retryable.insert(lessonID)
                        if let status = TranscriptionUpload.shared.rejection(fingerprint) {
                            messages[lessonID] = "上传未接收。\(Failure.http(status).localizedDescription)"
                        } else {
                            messages[lessonID] = "待核对：还没有找到云端任务，可手动继续上传。"
                        }
                    }
                    return
                }
                taskID = try JSONDecoder().decode(TaskReference.self, from: data).taskId
                guard Self.isHex(taskID, digits: 32) else { throw Failure.invalidReply }
                lesson.cloudTaskID = taskID
                try save(context)
            }
            retryable.remove(lessonID)
            guard Self.isHex(taskID, digits: 32) else { throw Failure.invalidReply }
            let path = "/v1/tasks/\(taskID)"

            if lesson.cloudReceiptSHA256 == nil {
                struct State: Decodable { let state: String }
                let (data, _) = try await send(path, expected: 200, token: token)
                try ensureCurrent(lesson, fingerprint: fingerprint)
                switch try JSONDecoder().decode(State.self, from: data).state {
                case "queued": messages[lessonID] = "云端排队中"; return
                case "running": messages[lessonID] = "Azure 英文转写中"; return
                case "unknown": messages[lessonID] = "待核对：服务端未确认完整结果。"; return
                case "quota_review": messages[lessonID] = "任务需要复核转写额度。"; return
                case "delivered", "expired":
                    messages[lessonID] = "该云端结果已领取或过期。"
                    return
                case "ready": break
                default: throw Failure.invalidReply
                }
                guard lesson.transcriptData == nil else {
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
                TranscriptionUpload.shared.clearRejection(fingerprint)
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
        let (data, response) = try await Self.foreground.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw Failure.invalidReply }
        guard response.statusCode == expected || (allowMissing && response.statusCode == 404) else {
            throw Failure.http(response.statusCode)
        }
        return (data, response)
    }
}

@MainActor
final class TranscriptionUpload: NSObject, URLSessionTaskDelegate {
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
              [400, 401, 409, 413, 415, 422].contains(response.statusCode),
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

