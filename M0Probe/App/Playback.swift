import AVFoundation
import Combine

@MainActor
final class Playback: ObservableObject {
    let player = AVPlayer()
    let speech = AVSpeechSynthesizer()
    @Published var position = 0.0
    @Published var duration = 0.0
    @Published var rate: Float = 1
    @Published var isPlaying = false
    @Published var error: String?
    private var observer: Any?
    private var itemStatus: NSKeyValueObservation?
    private var seekVersion = 0
    private var seeking = false

    init() {
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let current = self.player.currentTime().seconds
                if !self.seeking, current.isFinite { self.position = current }
                self.isPlaying = self.player.rate != 0
                if self.isPlaying, self.speech.isSpeaking { self.speech.stopSpeaking(at: .immediate) }
            }
        }
    }

    deinit {
        if let observer { player.removeTimeObserver(observer) }
    }

    func load(_ url: URL, duration: Double) {
        pause()
        speech.stopSpeaking(at: .immediate)
        seekVersion += 1
        seeking = false
        self.duration = duration
        position = 0
        let item = AVPlayerItem(url: url)
        itemStatus = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let failed = item.status == .failed
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                if failed { self.pause(); self.error = "视频加载失败，请检查编码或换一个文件。" }
            }
        }
        player.replaceCurrentItem(with: item)
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func toggle() {
        if isPlaying { pause(); return }
        guard player.currentItem != nil else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            speech.stopSpeaking(at: .immediate)
            if position >= duration { seek(to: 0) }
            player.playImmediately(atRate: rate)
            isPlaying = true
        } catch { self.error = "无法启用音频播放：\(error.localizedDescription)" }
    }

    func seek(to time: Double) {
        guard player.currentItem != nil else { return }
        seekVersion += 1
        let version = seekVersion
        seeking = true
        let target = Timeline.clamped(time, duration: duration)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor in
                guard let self, version == self.seekVersion else { return }
                self.seeking = false
                if finished { self.position = target }
            }
        }
    }

    func speak(_ text: String) {
        pause()
        guard let voice = AVSpeechSynthesisVoice(language: "en-US") else {
            error = "系统美式语音不可用，请在系统设置检查英语语音资源。"
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            speech.stopSpeaking(at: .immediate)
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            speech.speak(utterance)
        } catch { self.error = "无法启用朗读：\(error.localizedDescription)" }
    }
}