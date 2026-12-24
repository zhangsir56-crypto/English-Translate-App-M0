import Foundation
import AVFoundation
import PDFKit

struct ImportedFile: Sendable {
    let url: URL
    let duration: Double?
    let hasVideo: Bool
}

enum ImportFile {
    static func copy(_ source: URL, media: Bool, persistent: Bool = false) async throws -> ImportedFile {
        try await Task.detached(priority: .userInitiated) {
            guard let format = MediaFormat(fileExtension: source.pathExtension), format.isMedia == media else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let access = source.startAccessingSecurityScopedResource()
            defer { if access { source.stopAccessingSecurityScopedResource() } }
            let manager = FileManager.default
            let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0 else { throw CocoaError(.fileReadCorruptFile) }
            let directory = persistent ? LessonFiles.directory : manager.temporaryDirectory.appendingPathComponent("M0Imports", isDirectory: true)
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            let capacity = try directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
            if let capacity, capacity < Int64(size) + 1_000_000 { throw CocoaError(.fileWriteOutOfSpace) }
            let name = (persistent ? LessonFiles.importPrefix : "") + UUID().uuidString
            let destination = directory.appendingPathComponent(name).appendingPathExtension(format.rawValue)
            do {
                try manager.copyItem(at: source, to: destination)
                if media {
                    let asset = AVURLAsset(url: destination)
                    let playable = try await asset.load(.isPlayable)
                    let duration = try await asset.load(.duration).seconds
                    let tracks = try await asset.loadTracks(withMediaType: .audio)
                    guard playable, duration.isFinite, duration > 0, !tracks.isEmpty else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let videoTracks = try await asset.loadTracks(withMediaType: .video)
                    return ImportedFile(url: destination, duration: duration, hasVideo: format == .mp4 && !videoTracks.isEmpty)
                }
                guard let document = PDFDocument(url: destination), !document.isLocked, document.pageCount > 0 else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                return ImportedFile(url: destination, duration: nil, hasVideo: false)
            } catch {
                try? manager.removeItem(at: destination)
                throw error
            }
        }.value
    }
}