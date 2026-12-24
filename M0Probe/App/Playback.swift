import AVFoundation
import Combine
import MediaPlayer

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
    private(set) var seekVersion = 0
    private var seeking = false
    private var queryPresented = false
    private var notifications = Set<AnyCancellable>()
    private var remoteTargets: [(MPRemoteCommand, Any)] = []

    init() {
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let playing = self.player.timeControlStatus != .paused
                let playingChanged = self.isPlaying != playing
                if playingChanged { self.isPlaying = playing }
                let current = self.player.currentTime().seconds
                if !self.seeking, current.isFinite, playing || abs(current - self.position) >= 0.05 {
                    if self.position != current { self.position = current }
                }
                if playingChanged { self.updateNowPlaying() }
                if self.isPlaying, self.speech.isSpeaking { self.speech.stopSpeaking(at: .immediate) }
            }
        }
    }

    private func configureRemoteControls() {
        guard remoteTargets.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        for (command, action) in [
            (center.playCommand as MPRemoteCommand, 0), (center.pauseCommand, 1),
            (center.skipBackwardCommand, 2), (center.skipForwardCommand, 3)
        ] {
            let target = command.addTarget { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    switch action {
                    case 0: if !self.isPlaying { self.toggle() }
                    case 1: self.pause()
                    case 2: self.seek(to: self.position - 15)
                    default: self.seek(to: self.position + 15)
                    }
                }
                return .success
            }
            remoteTargets.append((command, target))
        }
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.preferredIntervals = [15]
        let seekTarget = center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let time = event.positionTime
            Task { @MainActor in self?.seek(to: time) }
            return .success
        }
        remoteTargets.append((center.changePlaybackPositionCommand, seekTarget))
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .sink { [weak self] _ in Task { @MainActor in self?.pause() } }.store(in: &notifications)
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .sink { [weak self] note in
                let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    Task { @MainActor in self?.pause() }
                }
            }.store(in: &notifications)
        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)
            .sink { [weak self] note in
                let item = note.object as? AVPlayerItem
                Task { @MainActor in
                    guard let self, item === self.player.currentItem else { return }
                    self.pause()
                    self.position = self.duration
                    self.updateNowPlaying()
                }
            }.store(in: &notifications)
    }

    func setTitle(_ title: String) {
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = title
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func updateNowPlaying() {
        guard player.currentItem != nil else { return }
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? rate : 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    deinit {
        for (command, target) in remoteTargets { command.removeTarget(target) }
        if let observer { player.removeTimeObserver(observer) }
    }

    func load(_ url: URL, duration: Double) {
        pause()
        configureRemoteControls()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: url.deletingPathExtension().lastPathComponent]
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
                if failed { self.pause(); self.error = "媒体加载失败，请检查编码或换一个文件。" }
            }
        }
        player.replaceCurrentItem(with: item)
    }

    // Remote play/skip commands must not restart or move the lesson under a query.
    func setQueryPresented(_ presented: Bool) {
        queryPresented = presented
        pause()
        if presented { speech.stopSpeaking(at: .immediate) }
    }

    func pause() {
        player.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func setRate(_ newRate: Float) {
        guard newRate.isFinite, newRate > 0 else { return }
        if rate != newRate { rate = newRate }
        player.defaultRate = newRate
        if isPlaying || player.timeControlStatus != .paused {
            player.rate = newRate
        }
        updateNowPlaying()
    }

    func toggle() {
        guard !queryPresented else { return }
        if isPlaying { pause(); return }
        guard player.currentItem != nil else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            speech.stopSpeaking(at: .immediate)
            if position >= duration { seek(to: 0) }
            player.defaultRate = rate
            player.playImmediately(atRate: rate)
            isPlaying = true
            updateNowPlaying()
        } catch { self.error = "无法启用音频播放：\(error.localizedDescription)" }
    }

    func captionTimingPosition() -> Double? {
        let position = player.currentTime().seconds
        guard !seeking, player.timeControlStatus == .playing, position.isFinite else { return nil }
        return position
    }

    func seek(to time: Double) {
        guard !queryPresented, player.currentItem != nil else { return }
        seekVersion += 1
        let version = seekVersion
        seeking = true
        let target = Timeline.clamped(time, duration: duration)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor in
                guard let self, version == self.seekVersion else { return }
                self.seeking = false
                if finished { self.position = target }
                if self.isPlaying || self.player.timeControlStatus != .paused {
                    self.player.defaultRate = self.rate
                    if self.player.rate != self.rate { self.player.rate = self.rate }
                }
                self.updateNowPlaying()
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