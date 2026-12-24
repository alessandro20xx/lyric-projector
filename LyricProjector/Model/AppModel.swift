import AppKit
import AVFoundation
import Foundation
import Observation

@Observable
final class AppModel {
    let songs: [Song]

    private(set) var songIndex = 0
    var tuning = Tuning.standard
    let glow = 1.0
    let lift = 1.0
    var showTuner = false
    private(set) var idle = false
    private(set) var isPlaying = false
    private(set) var isMuted = false
    private(set) var displayTimeMs = 0.0
    var holdLightOverride: Bool?

    var song: Song { songs[songIndex] }
    var holdLight: Bool { holdLightOverride ?? song.holdLight }

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var fallbackStart = Date()
    @ObservationIgnored private var fallbackElapsed = 0.0
    @ObservationIgnored private var scrubbing = false
    @ObservationIgnored private var displayTimer: Timer?
    @ObservationIgnored private var idleTimer: Timer?
    @ObservationIgnored private var hoveringControls = false
    @ObservationIgnored private var eventMonitor: Any?

    static let idleSeconds = 2.5
    static let volume: Float = 0.6

    init() {
        songs = Library.load()
        if !songs.isEmpty { load(index: 0, autoplay: true) }
        displayTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, !self.scrubbing else { return }
            self.displayTimeMs = self.lyricTimeMs()
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .leftMouseDragged, .rightMouseDown, .scrollWheel, .keyDown]) { [weak self] event in
            self?.wake()
            return event
        }
        wake()
    }

    deinit {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
    }

    func select(_ index: Int) {
        guard songs.indices.contains(index), index != songIndex else { return }
        load(index: index, autoplay: isPlaying)
    }

    func next() {
        guard !songs.isEmpty else { return }
        load(index: (songIndex + 1) % songs.count, autoplay: isPlaying)
    }

    func previous() {
        guard !songs.isEmpty else { return }
        load(index: (songIndex - 1 + songs.count) % songs.count, autoplay: isPlaying)
    }

    func togglePlay() {
        guard !songs.isEmpty else { return }
        if isPlaying {
            fallbackElapsed = lyricTimeMs()
            player?.pause()
            isPlaying = false
        } else {
            fallbackStart = Date()
            player?.play()
            isPlaying = true
        }
    }

    func toggleMute() {
        isMuted.toggle()
        player?.volume = isMuted ? 0 : Self.volume
    }

    func skip(by seconds: Double) {
        seek(to: lyricTimeMs() + seconds * 1000)
    }

    func seek(to ms: Double) {
        guard !songs.isEmpty else { return }
        let clamped = min(max(0, ms), song.durationMs - 1)
        fallbackElapsed = clamped
        fallbackStart = Date()
        player?.currentTime = (clamped + song.offsetMs) / 1000
        displayTimeMs = clamped
    }

    func beginScrub() {
        scrubbing = true
    }

    func endScrub() {
        scrubbing = false
    }

    func lyricTimeMs() -> Double {
        guard !songs.isEmpty else { return 0 }
        if let player {
            return min(max(0, player.currentTime * 1000 - song.offsetMs), song.durationMs - 1)
        }
        let running: Double = isPlaying ? Date().timeIntervalSince(fallbackStart) * 1000 : 0
        return (fallbackElapsed + running).truncatingRemainder(dividingBy: song.durationMs)
    }

    func setHoveringControls(_ hovering: Bool) {
        hoveringControls = hovering
        wake()
    }

    func wake() {
        if idle { idle = false }
        idleTimer?.invalidate()
        guard !hoveringControls else { return }
        idleTimer = Timer.scheduledTimer(withTimeInterval: Self.idleSeconds, repeats: false) { [weak self] _ in
            guard let self, !self.hoveringControls else { return }
            self.idle = true
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    private func load(index: Int, autoplay: Bool) {
        player?.stop()
        songIndex = index
        holdLightOverride = nil
        fallbackElapsed = 0
        fallbackStart = Date()
        displayTimeMs = 0
        player = songs[index].audioURL.flatMap { try? AVAudioPlayer(contentsOf: $0) }
        player?.numberOfLoops = -1
        player?.volume = isMuted ? 0 : Self.volume
        player?.prepareToPlay()
        player?.currentTime = songs[index].offsetMs / 1000
        if autoplay {
            player?.play()
            isPlaying = true
        }
    }
}
