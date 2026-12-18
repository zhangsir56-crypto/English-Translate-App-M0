import SwiftUI
import AVFoundation
import CryptoKit

@MainActor
@Observable
final class QueryAudio {
    enum Source { case human, azure, system, podcast }
    private(set) var active: Source?
    private(set) var loading = false
    private(set) var message: String?
    var rate: Float = 1 {
        didSet {
            player?.rate = rate
            podcast?.defaultRate = rate
            if let podcast, podcast.rate != 0 { podcast.rate = rate }
        }
    }
    private var player: AVAudioPlayer?
    private(set) var podcast: AVPlayer?
    private var speech: AVSpeechSynthesizer?
    private var work: Task<Void, Never>?
    private var cached: (text: String, data: Data)?

    struct Credit: Decodable, Sendable {
        let author: String
        let source: URL
        let license: String
        let embedded: [String]
        let codec: String
        var originalFormat: String? = nil
        var articleMatch: Bool? = nil
        var readingLabel: String? = nil
        var speaker: String? = nil
        var region: String? = nil

        func choiceLabel(second: Bool) -> String? {
            guard speaker != nil else { return readingLabel }
            let name = second ? "发音人 B" : "发音人 A"
            return name + (region.map { " · " + $0 } ?? "")
        }

        func canCompare(with other: Credit) -> Bool {
            guard source != other.source else { return false }
            if let speaker, let next = other.speaker {
                return readingLabel == nil && other.readingLabel == nil &&
                    speaker.caseInsensitiveCompare(next) != .orderedSame
            }
            guard speaker == nil, other.speaker == nil,
                  let readingLabel, let next = other.readingLabel else { return false }
            return readingLabel != next
        }
    }

    private static let catalog: [String: Credit] = {
        guard let url = Bundle.main.url(forResource: "index", withExtension: "json",
                                        subdirectory: "USRecordings"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: Credit].self, from: data)
        else { return [:] }
        return decoded
    }()

    struct Match {
        let word: String
        let related: Bool
        let credit: Credit
        let url: URL?
    }

    static func match(_ text: String) -> Match? {
        guard text.utf16.count <= 256 else { return nil }
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,!?:;()[]\"“”。！？，"))
        var key = text.trimmingCharacters(in: edges)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "‑", with: "-")
            .replacingOccurrences(of: "‐", with: "-")
        if key.count > 2, key.first == "'", key.last == "'" {
            key = String(key.dropFirst().dropLast()).trimmingCharacters(in: edges)
        }
        key = key.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !key.isEmpty, !key.contains("@"), key.utf8.count <= 64, key.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        key = key.lowercased()
        if key == "complimentary" {
            guard let url = Bundle.main.url(forResource: "En-us-complimentary", withExtension: "wav")
            else { return nil }
            let credit = Credit(author: "DroEsperanto",
                                source: URL(string: "https://commons.wikimedia.org/wiki/File:En-us-complimentary.ogg")!,
                                license: "Public domain", embedded: ["Creative Commons BY"], codec: "wav")
            return Match(word: key, related: false, credit: credit, url: url)
        }
        if let credit = catalog[key] {
            return bundledMatch(key, credit: credit, related: false)
        }
        if let credit = RecordingLibrary.shared.pack?.credits[key] {
            return Match(word: key, related: false, credit: credit, url: nil)
        }
        // Only a complete noun phrase may be offered without its leading article.
        let words = key.components(separatedBy: " ")
        guard (3...5).contains(words.count), ["a", "an", "the"].contains(words[0]),
              !["a", "an", "the", "few", "little", "lot", "bit", "most", "least", "only", "other", "same"].contains(words[1]),
              !words.dropFirst().contains(where: { ["no", "not", "never", "without"].contains($0) })
        else { return nil }
        let phrase = words.dropFirst().joined(separator: " ")
        guard let credit = catalog[phrase], credit.articleMatch == true else { return nil }
        return bundledMatch(phrase, credit: credit, related: true)
    }

    private static func bundledMatch(_ word: String, credit: Credit, related: Bool) -> Match? {
        guard let url = Bundle.main.url(forResource: word, withExtension: "m4a", subdirectory: "USRecordings")
        else { return nil }
        return Match(word: word, related: related, credit: credit, url: url)
    }

    // A second recording is available only through an explicit choice for this headword.
    static func alternate(for primary: Match) -> Match? {
        guard !primary.related, primary.credit.speaker != nil || primary.credit.readingLabel != nil,
              let credit = catalog[primary.word + "@2"], primary.credit.canCompare(with: credit),
              let url = Bundle.main.url(forResource: primary.word + "@2", withExtension: "m4a",
                                        subdirectory: "USRecordings") else { return nil }
        return Match(word: primary.word, related: false, credit: credit, url: url)
    }

    static func credit(_ text: String) -> Credit? { match(text)?.credit }

    static func recording(_ text: String) -> URL? { match(text)?.url }

    static var bundledCount: Int { catalog.count + 1 }

    static var builtInWords: Set<String> { Set(catalog.keys.filter { !$0.hasSuffix("@2") }).union(["complimentary"]) }

    static func accepts(_ text: String) -> Bool {
        text.utf16.count <= 100 &&
        text.range(of: #"^[A-Za-z0-9 '’&.,!?():;-]+\z"#, options: .regularExpression) != nil &&
        text.range(of: "[A-Za-z]", options: .regularExpression) != nil
    }

    func stop(clear: Bool = false) {
        work?.cancel()
        work = nil
        podcast?.pause()
        podcast?.currentItem?.cancelPendingSeeks()
        podcast?.replaceCurrentItem(with: nil)
        podcast = nil
        player?.stop()
        player = nil
        speech?.stopSpeaking(at: .immediate)
        speech = nil
        active = nil
        loading = false
        message = nil
        if clear { cached = nil }
    }

    func toggle(_ source: Source, text: String, human: Match? = nil, clip: PodcastClip? = nil) {
        let wasActive = active == source
        stop()
        guard !wasActive else { return }
        active = source
        work = Task {
            defer {
                if !Task.isCancelled {
                    active = nil
                    loading = false
                    player = nil
                    speech = nil
                    work = nil
                }
            }
            do {
                try Task.checkCancellation()
                switch source {
                case .podcast:
                    guard let clip else { return }
                    try await playPodcast(clip)
                    return
                case .human:
                    let match = human ?? Self.match(text)
                    if let url = match?.url {
                        player = try AVAudioPlayer(contentsOf: url)
                    } else if let word = match?.word, let data = RecordingLibrary.shared.pack?.audio(word) {
                        player = try AVAudioPlayer(data: data)
                    } else {
                        message = "未收录该选文的真人美音。"
                        return
                    }
                case .azure:
                    let data: Data
                    if let cached, cached.text == text {
                        data = cached.data
                    } else {
                        loading = true
                        data = try await CloudTranscription.shared.pronunciation(text)
                        try Task.checkCancellation()
                        loading = false
                    }
                    player = try AVAudioPlayer(data: data)
                    cached = (text, data)
                case .system:
                    guard let voice = AVSpeechSynthesisVoice(language: "en-US") else {
                        message = "请先在系统设置中安装美式英语语音。"
                        return
                    }
                    let utterance = AVSpeechUtterance(string: text)
                    utterance.voice = voice
                    speech = AVSpeechSynthesizer()
                    try activate()
                    speech?.speak(utterance)
                    repeat { try await Task.sleep(for: .milliseconds(100)) } while speech?.isSpeaking == true
                    return
                }
                guard let player else { return }
                try activate()
                configure(player)
                guard player.prepareToPlay(), player.play() else {
                    message = "音频无法播放，请重新点按。"
                    cached = nil
                    return
                }
                while player.isPlaying { try await Task.sleep(for: .milliseconds(80)) }
            } catch {
                guard !Task.isCancelled else { return }
                message = error.localizedDescription
            }
        }
    }

    private func playPodcast(_ clip: PodcastClip) async throws {
        guard FileManager.default.isReadableFile(atPath: clip.url.path) else {
            message = "找不到课程媒体，无法播放原声。"
            return
        }
        // A separate item keeps the lesson's seek position, video and lock-screen progress intact.
        let item = AVPlayerItem(url: clip.url)
        item.audioTimePitchAlgorithm = .timeDomain
        item.forwardPlaybackEndTime = CMTime(seconds: clip.end, preferredTimescale: 1000)
        let preview = AVPlayer(playerItem: item)
        preview.actionAtItemEnd = .pause
        podcast = preview
        defer {
            preview.pause()
            if podcast === preview { podcast = nil }
        }
        loading = true
        let clock = ContinuousClock()
        var deadline = clock.now.advanced(by: .seconds(8))
        while item.status == .unknown && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        try Task.checkCancellation()
        guard item.status == .readyToPlay else {
            message = "课程媒体暂时无法播放，请检查文件。"
            return
        }
        let positioned = await preview.seek(to: CMTime(seconds: clip.start, preferredTimescale: 1000),
                                            toleranceBefore: .zero, toleranceAfter: .zero)
        try Task.checkCancellation()
        guard positioned else {
            message = "无法定位这段字幕，请重新选择。"
            return
        }
        try activate()
        loading = false
        preview.defaultRate = rate
        preview.playImmediately(atRate: rate)
        // AVFoundation enforces the boundary. Poll only to clear UI and detect stalls.
        var last = clip.start
        deadline = clock.now.advanced(by: .seconds(8))
        while true {
            try await Task.sleep(for: .milliseconds(80))
            let current = preview.currentTime().seconds
            if item.status == .failed || clock.now >= deadline {
                message = "原声播放中断，请重新点按。"
                return
            }
            if current >= clip.end || preview.timeControlStatus == .paused { return }
            if current > last {
                last = current
                deadline = clock.now.advanced(by: .seconds(8))
            }
        }
    }

    func configure(_ player: AVAudioPlayer) {
        player.enableRate = true
        player.rate = rate
    }

    private func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
    }
}

struct RecordingAttribution: View {
    let credit: QueryAudio.Credit

    var body: some View {
        Link("\(credit.author) · Commons 原件及署名", destination: credit.source)
        let isWAV = credit.codec == "wav"
        let original = credit.originalFormat ?? "OGG"
        let conversion = isWAV ? "OGG 转 WAV" : "\(original) 转 \(credit.codec.uppercased())，调整音量并增加首尾静音"
        let label = credit.license == "Public domain" ? "文件页声明公有领域" :
            (credit.license == "CC0" ? "CC0 1.0" : credit.license)
        if credit.license.hasPrefix("CC BY "), let url = URL(string: "https://creativecommons.org/licenses/by/\(credit.license.suffix(3))/") {
            Link("转码录音沿用 \(credit.license) 许可", destination: url)
        }
        if credit.license.hasPrefix("CC BY-SA "),
           let licenseURL = URL(string: "https://creativecommons.org/licenses/by-sa/\(credit.license.suffix(3))/") {
            Link("转码录音沿用 \(credit.license) 许可", destination: licenseURL)
        }
        let note = credit.embedded.contains("Creative Commons BY") ? " · 原件内标 CC BY（版本未注明）" : ""
        if credit.embedded.contains("Creative Commons BY-CA") {
            Text("原件另标 Creative Commons BY-CA，采用文件页列明的许可。")
                .font(.caption).foregroundStyle(.secondary)
        }
        Text("\(label)\(note) · \(conversion)")
            .font(.caption).foregroundStyle(.secondary)
    }
}

// USA1: Ed25519 signature, magic, big-endian JSON size, JSON, concatenated M4A.
// All bytes after the signature are signed. No archive paths are extracted.
struct USRecordingPack: Sendable {
    struct Entry: Decodable, Sendable {
        let word: String
        let size: Int
        let sha256: String
        let credit: QueryAudio.Credit

        enum CodingKeys: String, CodingKey { case word, size, sha256 }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            word = try container.decode(String.self, forKey: .word)
            size = try container.decode(Int.self, forKey: .size)
            sha256 = try container.decode(String.self, forKey: .sha256)
            credit = try QueryAudio.Credit(from: decoder)
        }
    }
    struct Header: Decodable {
        let version: Int
        let entries: [Entry]
    }

    enum Failure: Error { case invalid, outdated, alreadyBundled }
    let version: Int
    let credits: [String: QueryAudio.Credit]
    private let ranges: [String: Range<Int>]
    private let bytes: Data

    static let maximum = 64 * 1024 * 1024
    static var installedURL: URL {
        URL.applicationSupportDirectory.appendingPathComponent("AmericanEnglish.uspack")
    }

    static func load(_ url: URL) throws -> Self {
        let properties = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard properties.isRegularFile == true, let size = properties.fileSize, size <= maximum,
              let keyURL = Bundle.main.url(forResource: "extension", withExtension: "pub",
                                           subdirectory: "USRecordings") else { throw Failure.invalid }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        data.reserveCapacity(size)
        while data.count < size {
            guard let chunk = try handle.read(upToCount: min(1024 * 1024, size - data.count)),
                  !chunk.isEmpty else { throw Failure.invalid }
            data.append(chunk)
        }
        if let trailing = try handle.read(upToCount: 1), !trailing.isEmpty {
            throw Failure.invalid
        }
        return try Self(data: data, publicKey: Data(contentsOf: keyURL))
    }

    init(data: Data, publicKey: Data) throws {
        guard data.count > 72, data.count <= Self.maximum,
              data[64..<68] == Data("USA1".utf8) else { throw Failure.invalid }
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
        guard key.isValidSignature(data.prefix(64), for: data.dropFirst(64)) else { throw Failure.invalid }
        let size = data[68..<72].reduce(0) { $0 * 256 + Int($1) }
        var offset = 72 + size
        guard size <= 8388608, offset < data.count else { throw Failure.invalid }
        let header = try JSONDecoder().decode(Header.self, from: data[72..<offset])
        guard header.version > 0, (1...20000).contains(header.entries.count) else { throw Failure.invalid }
        var credits = [String: QueryAudio.Credit]()
        var ranges = [String: Range<Int>]()
        for entry in header.entries {
            let word = entry.word
            guard word.range(of: #"^[a-z]{3,12}\z"#, options: .regularExpression) != nil,
                  word != "potassium", word != "complimentary", credits[word] == nil,
                  entry.size > 8, entry.size <= min(500000, data.count - offset),
                  entry.credit.source.absoluteString == "https://commons.wikimedia.org/wiki/File:En-us-\(word).ogg",
                  !entry.credit.author.isEmpty,
                  ["CC BY-SA 3.0", "CC BY-SA 4.0"].contains(entry.credit.license),
                  ["aac", "alac"].contains(entry.credit.codec) else { throw Failure.invalid }
            let range = offset..<(offset + entry.size)
            guard data[(offset+4)..<(offset+8)] == Data("ftyp".utf8),
                  SHA256.hash(data: data[range]).map({ String(format: "%02x", $0) }).joined() == entry.sha256
            else { throw Failure.invalid }
            credits[word] = entry.credit
            ranges[word] = range
            offset = range.upperBound
        }
        guard offset == data.count else { throw Failure.invalid }
        version = header.version
        self.credits = credits
        self.ranges = ranges
        bytes = data
    }

    func audio(_ word: String) -> Data? {
        guard let range = ranges[word] else { return nil }
        return bytes.subdata(in: range)
    }

    func install(at url: URL, replacing oldVersion: Int) throws {
        guard version > oldVersion else { throw Failure.outdated }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try bytes.write(to: url, options: .atomic)
    }
}

@MainActor
@Observable
final class RecordingLibrary {
    static let shared = RecordingLibrary()
    private(set) var pack: USRecordingPack?
    private(set) var busy = false
    private(set) var message: String?

    private init() {
        if FileManager.default.fileExists(atPath: USRecordingPack.installedURL.path) {
            read(USRecordingPack.installedURL, importing: false)
        }
    }

    func read(_ url: URL, importing: Bool) {
        guard !busy else { return }
        busy = true
        message = nil
        let current = pack?.version ?? 0
        let bundled = QueryAudio.builtInWords
        Task {
            defer { busy = false }
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    let access = importing && url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let candidate = try USRecordingPack.load(url)
                    guard candidate.credits.keys.contains(where: { !bundled.contains($0) }) else {
                        throw USRecordingPack.Failure.alreadyBundled
                    }
                    if importing {
                        try candidate.install(at: USRecordingPack.installedURL, replacing: current)
                    }
                    return candidate
                }.value
                pack = loaded
                if importing { message = "录音包已安装，断网也可使用。" }
            } catch USRecordingPack.Failure.alreadyBundled {
                message = "此包中的录音已全部内置，无需导入。"
            } catch USRecordingPack.Failure.outdated {
                message = "请选择版本更新的录音包。"
            } catch {
                message = "无法读取或验证录音包，原有录音仍可使用。"
            }
        }
    }

    func remove() {
        guard !busy else { return }
        do {
            try FileManager.default.removeItem(at: USRecordingPack.installedURL)
            pack = nil
            message = "已移除扩展包，内置录音保留。"
        } catch {
            message = "无法移除录音包。"
        }
    }
}
