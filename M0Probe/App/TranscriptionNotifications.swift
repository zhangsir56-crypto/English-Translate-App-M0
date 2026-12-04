import Foundation
import Observation
import UIKit
import UserNotifications

struct TranscriptionNotificationRoute: Equatable, Sendable {
    let taskID: String
    let fingerprint: String

    init?(payload: [AnyHashable: Any]) {
        guard let taskID = payload["taskId"] as? String, CloudTranscription.isHex(taskID, digits: 32),
              let fingerprint = payload["mediaSHA256"] as? String,
              CloudTranscription.isHex(fingerprint, digits: 64) else { return nil }
        self.taskID = taskID
        self.fingerprint = fingerprint
    }

    @MainActor
    func matches(_ lesson: Lesson) -> Bool {
        guard lesson.modelContext != nil, !lesson.isDeleted, lesson.mediaFingerprint == fingerprint else { return false }
        if lesson.cloudTaskID == taskID || lesson.lastCloudTaskID == taskID { return true }
        return lesson.cloudTaskID == nil && lesson.cloudMediaSHA256 == fingerprint
    }
}

@MainActor
@Observable
final class TranscriptionNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = TranscriptionNotifications()
    private(set) var pendingRoute: TranscriptionNotificationRoute?

    func refreshRegistration(askPermission: Bool = false) async {
        guard (try? CloudTranscription.shared.credential()) != nil else { return }
        let center = UNUserNotificationCenter.current()
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined && askPermission {
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound])
                status = granted ? .authorized : .denied
            } catch { return }
        }

        switch status {
        case .authorized, .provisional, .ephemeral:
            UIApplication.shared.registerForRemoteNotifications()
        case .denied:
            UIApplication.shared.unregisterForRemoteNotifications()
            Task { try? await CloudTranscription.shared.setNotificationToken("") }
        default:
            break
        }
    }

    func register(_ token: Data) async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        guard [.authorized, .provisional, .ephemeral].contains(status) else { return }
        let hex = token.map { String(format: "%02x", $0) }.joined()
        try? await CloudTranscription.shared.setNotificationToken(hex)
    }

    func dismissRoute() { pendingRoute = nil }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions { [] }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let route = TranscriptionNotificationRoute(payload: response.notification.request.content.userInfo)
        else { return }
        await MainActor.run { self.pendingRoute = route }
    }
}

