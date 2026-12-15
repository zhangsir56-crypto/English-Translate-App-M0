import Foundation
import SwiftData
import CryptoKit

@Model
final class Lesson {
    @Attribute(.unique) var id: UUID
    var title: String
    var mediaPath: String?
    var mediaFingerprint: String?
    var pdfPath: String?
    var pdfFingerprint: String?
    var transcriptData: Data?
    var cloudMediaSHA256: String?
    var cloudBilingual: Bool?
    var cloudTaskID: String?
    var lastCloudTaskID: String?
    var cloudReceiptSHA256: String?
    var duration: Double
    var hasVideo: Bool
    var position: Double
    var pdfPage: Int
    var createdAt: Date

    init(title: String) {
        id = UUID()
        self.title = title
        duration = 0
        hasVideo = false
        position = 0
        pdfPage = 0
        createdAt = Date()
    }
}

enum LessonFiles {
    // A cleanup snapshot can predate an import. Reconsider this session's files on next launch.
    static let importPrefix = UUID().uuidString + "-"
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lessons", isDirectory: true)
    }

    static func url(_ path: String) -> URL { directory.appendingPathComponent(path) }

    static func removeUnreferenced(in directory: URL, keeping paths: Set<String>) throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: directory.path) else { return }
        for url in try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) {
            if !url.lastPathComponent.hasPrefix(importPrefix), !paths.contains(url.lastPathComponent),
               try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                try manager.removeItem(at: url)
            }
        }
    }

    static func totalBytes(in directory: URL = directory) -> Int64 {
        let manager = FileManager.default
        guard let urls = try? manager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]
        ) else { return 0 }
        return urls.reduce(Int64(0)) { total, url in
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true, let size = values.fileSize else { return total }
            return total + Int64(size)
        }
    }

    static func fingerprint(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty { hash.update(data: data) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
