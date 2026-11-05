import Foundation
import AVFoundation

struct ImportedFile: Sendable {
    let url: URL
    let duration: Double?
}

enum ImportFile {
    static func copy(_ source: URL, video: Bool) async throws -> ImportedFile {
        try await Task.detached(priority: .userInitiated) {
            let access = source.startAccessingSecurityScopedResource()
            defer { if access { source.stopAccessingSecurityScopedResource() } }
            let manager = FileManager.default
            let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0 else { throw CocoaError(.fileReadCorruptFile) }
            // shortcut: M0 仅保留会话临时副本，进入 M1 后改为持久化资料目录。
            let directory = manager.temporaryDirectory.appendingPathComponent("M0Imports", isDirectory: true)
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            let capacity = try directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
            if let capacity, capacity < Int64(size) + 1_000_000 { throw CocoaError(.fileWriteOutOfSpace) }
            let destination = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(video ? "mp4" : "pdf")
            do {
                try manager.copyItem(at: source, to: destination)
                if video {
                    let asset = AVURLAsset(url: destination)
                    let playable = try await asset.load(.isPlayable)
                    let duration = try await asset.load(.duration).seconds
                    let tracks = try await asset.loadTracks(withMediaType: .audio)
                    guard playable, duration.isFinite, duration > 0, !tracks.isEmpty else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    return ImportedFile(url: destination, duration: duration)
                }
                return ImportedFile(url: destination, duration: nil)
            } catch {
                try? manager.removeItem(at: destination)
                throw error
            }
        }.value
    }
}