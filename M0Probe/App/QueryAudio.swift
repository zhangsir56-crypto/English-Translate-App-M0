import SwiftUI
import AVFoundation

@MainActor
@Observable
final class QueryAudio {
    enum Source { case human, azure, system }
    private(set) var active: Source?
    private(set) var loading = false
    private(set) var message: String?
    var rate: Float = 1 {
        didSet { player?.rate = rate }
    }
    private var player: AVAudioPlayer?
    private var speech: AVSpeechSynthesizer?
    private var work: Task<Void, Never>?
    private var cached: (text: String, data: Data)?

    struct Credit: Decodable {
        let author: String
        let source: URL
        let license: String
        let embedded: [String]
        let codec: String
    }

    private static let catalog: [String: Credit] = {
        guard let url = Bundle.main.url(forResource: "index", withExtension: "json",
                                        subdirectory: "USRecordings"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: Credit].self, from: data)
        else { return [:] }
        return decoded
    }()

    private static func key(_ text: String) -> String {
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard word.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) })
        else { return "" }
        return word.lowercased()
    }

    static func credit(_ text: String) -> Credit? {
        let word = key(text)
        if word == "complimentary" {
            return Credit(author: "DroEsperanto",
                          source: URL(string: "https://commons.wikimedia.org/wiki/File:En-us-complimentary.ogg")!,
                          license: "Public domain", embedded: ["Creative Commons BY"], codec: "wav")
        }
        return catalog[word]
    }

    static func recording(_ text: String) -> URL? {
        let word = key(text)
        if word == "complimentary" {
            return Bundle.main.url(forResource: "En-us-complimentary", withExtension: "wav")
        }
        guard catalog[word] != nil else { return nil }
        return Bundle.main.url(forResource: word, withExtension: "m4a", subdirectory: "USRecordings")
    }

    static func accepts(_ text: String) -> Bool {
        text.utf16.count <= 100 &&
        text.range(of: #"^[A-Za-z0-9 '’&.,!?():;-]+\z"#, options: .regularExpression) != nil &&
        text.range(of: "[A-Za-z]", options: .regularExpression) != nil
    }

    func stop(clear: Bool = false) {
        work?.cancel()
        work = nil
        player?.stop()
        player = nil
        speech?.stopSpeaking(at: .immediate)
        speech = nil
        active = nil
        loading = false
        message = nil
        if clear { cached = nil }
    }

    func toggle(_ source: Source, text: String) {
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
                case .human:
                    guard let url = Self.recording(text) else {
                        message = "未收录该选文的真人美音。"
                        return
                    }
                    player = try AVAudioPlayer(contentsOf: url)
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
    let text: String

    var body: some View {
        if let credit = QueryAudio.credit(text) {
            Link("\(credit.author) · Commons 原件及署名", destination: credit.source)
            let isWAV = credit.codec == "wav"
            let conversion = isWAV ? "OGG 转 WAV" : "OGG 转 \(credit.codec.uppercased())，调整音量并增加首尾静音"
            let label = credit.license == "CC0" ? "CC0 1.0" : "文件页声明公有领域"
            let note = credit.embedded.contains("Creative Commons BY") ? " · 原件内标 CC BY（版本未注明）" : ""
            Text("\(label)\(note) · \(conversion)")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct QueryAudioSection: View {
    let text: String
    let audio: QueryAudio

    var body: some View {
        let human = QueryAudio.recording(text) != nil
        let online = QueryAudio.accepts(text)
        Section {
            control(.human, "真人美音 · Wiktionary / Commons")
                .disabled(!human)
            if human {
                RecordingAttribution(text: text)
            } else {
                Text("未收录该选文的真人美音").foregroundStyle(.secondary)
            }
            control(.azure, audio.loading ? "取消合成 · Azure" : "美式合成朗读 · Azure")
                .disabled(!online)
            if !online {
                Text("合成支持 100 字符以内的英文及常用标点。").foregroundStyle(.secondary)
            }
            if human || online {
                Picker("发音倍速", selection: Binding(get: { audio.rate }, set: { audio.rate = $0 })) {
                    ForEach(PlaybackRateMenu.supportedRates, id: \.self) { rate in
                        Text(String(format: "%.3g×", Double(rate))).tag(rate)
                    }
                }
                .pickerStyle(.segmented)
            }
            if text.contains(where: \.isWhitespace) || !online {
                control(.system, "系统朗读 · en-US · 默认语速")
            }
            if let message = audio.message { Text(message).foregroundStyle(.secondary) }
        } header: {
            Text("美式发音")
        } footer: {
            Text("倍速仅用于真人和 Azure。点按 Azure 才发送选文，发出后取消也可能消耗语音额度。成功后可在本次查询内重播。")
        }
    }

    private func control(_ source: QueryAudio.Source, _ title: String) -> some View {
        Button {
            audio.toggle(source, text: text)
        } label: {
            Label(title, systemImage: audio.active == source ? "stop.fill" : "speaker.wave.2")
        }
        .accessibilityValue(audio.active == source ? (audio.loading ? "正在合成" : "正在播放，点按停止") : "")
    }
}
