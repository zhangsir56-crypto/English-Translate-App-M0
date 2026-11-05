enum MediaFormat: String, Sendable {
    case mp3, mp4, pdf

    init?(fileExtension: String) {
        self.init(rawValue: fileExtension.lowercased())
    }

    var isMedia: Bool { self != .pdf }
}
