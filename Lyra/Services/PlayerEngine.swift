//
//  PlayerEngine.swift
//  Lyra
//

import AVFoundation
import Foundation
import MediaPlayer
import Observation
import UIKit

/// Thread-safe bridge from the audio render thread to the main actor.
final class AudioLevelBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Float = 0

    func push(_ level: Float) {
        lock.lock()
        value = level
        lock.unlock()
    }

    var latest: Float {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

/// What the engine does when a track reaches its end.
enum RepeatMode: String, CaseIterable {
    case off
    case all
    case one
}

@MainActor
@Observable
final class PlayerEngine {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let musicPlayer = MPMusicPlayerController.systemMusicPlayer
    private let levelBridge = AudioLevelBridge()

    private(set) var queue: [Track] = []
    private(set) var currentIndex = 0
    private(set) var isPlaying = false
    private(set) var lastError: String?
    private(set) var isShuffled = false

    func clearError() { lastError = nil }

    /// What happens when a track ends or the queue runs past its last song.
    var repeatMode: RepeatMode = .off

    /// The queue order before shuffling, put back when shuffle is turned off.
    private var unshuffledOrder: [Track] = []

    private var audioFile: AVAudioFile?
    private var seekBase: TimeInterval = 0
    private var tapInstalled = false
    private var nodesConnected = false
    private var endTimer: Timer?
    private var libraryStartTime: Date = .distantPast

    /// Sleep-timer fade multiplier applied to the main mixer volume.
    private(set) var fadeVolume: Float = 1 {
        didSet { engine.mainMixerNode.volume = fadeVolume }
    }

    func setFadeVolume(_ value: Double) {
        fadeVolume = Float(min(max(value, 0), 1))
    }

    var currentTrack: Track? {
        queue.indices.contains(currentIndex) ? queue[currentIndex] : nil
    }

    var duration: TimeInterval {
        currentTrack?.duration ?? 0
    }

    /// Tracks queued after the one playing now, in play order.
    var upNext: [Track] {
        guard !queue.isEmpty, currentIndex + 1 < queue.count else { return [] }
        return Array(queue[(currentIndex + 1)...])
    }

    var currentLevel: Float { levelBridge.latest }

    var currentTime: TimeInterval {
        if currentTrack?.source == .mediaLibrary {
            return max(0, musicPlayer.currentPlaybackTime)
        }
        guard audioFile != nil else { return seekBase }
        guard let nodeTime = player.lastRenderTime,
              let playerTime = player.playerTime(forNodeTime: nodeTime),
              playerTime.sampleRate > 0 else { return seekBase }
        let seconds = Double(playerTime.sampleTime) / playerTime.sampleRate
        return min(max(0, seekBase + seconds), max(duration, seekBase))
    }

    private var autoplayNext: Bool {
        UserDefaults.standard.bool(forKey: "autoplayNext")
    }

    init() {
        configureAudioSession()
        engine.attach(player)
        setupRemoteCommands()
    }

    func play(_ track: Track, in tracks: [Track], index: Int) {
        guard tracks.indices.contains(index) else { return }
        unshuffledOrder = tracks
        if isShuffled {
            var rest = tracks
            rest.remove(at: index)
            rest.shuffle()
            queue = [tracks[index]] + rest
            currentIndex = 0
        } else {
            queue = tracks
            currentIndex = index
        }
        start(track: track, at: 0)
    }

    func pause() {
        if currentTrack?.source == .mediaLibrary {
            musicPlayer.pause()
        } else {
            player.pause()
        }
        isPlaying = false
        endTimer?.invalidate()
        updateNowPlaying()
    }

    func resume() {
        guard !isPlaying else { return }
        if currentTrack?.source == .mediaLibrary {
            musicPlayer.play()
            isPlaying = true
            beginEndTimer()
            return
        }
        guard audioFile != nil else { return }
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }
        player.play()
        isPlaying = true
        beginEndTimer()
        updateNowPlaying()
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { resume() }
    }

    func seek(to time: TimeInterval) {
        guard let track = currentTrack else { return }
        let clamped = max(0, min(time, max(duration - 0.05, 0)))
        if track.source == .mediaLibrary {
            musicPlayer.currentPlaybackTime = clamped
            return
        }
        start(track: track, at: clamped)
        if !isPlaying { pause() }
    }

    func next() {
        guard !queue.isEmpty else { return }
        if currentIndex + 1 < queue.count {
            currentIndex += 1
            start(track: queue[currentIndex], at: 0)
        } else if repeatMode == .all, queue.count > 1 {
            currentIndex = 0
            start(track: queue[currentIndex], at: 0)
        }
    }

    func previous() {
        if currentTime > 3 {
            seek(to: 0)
        } else if currentIndex > 0 {
            currentIndex -= 1
            start(track: queue[currentIndex], at: 0)
        } else if repeatMode == .all, queue.count > 1 {
            currentIndex = queue.count - 1
            start(track: queue[currentIndex], at: 0)
        } else {
            seek(to: 0)
        }
    }

    // MARK: - Queue

    /// Starts the given queued track, wherever it currently sits in the queue.
    func jump(to track: Track) {
        guard let index = queue.firstIndex(where: { $0.id == track.id }) else { return }
        currentIndex = index
        start(track: queue[index], at: 0)
    }

    /// Reorders the stretch of the queue that comes after the current track.
    func moveUpNext(from source: IndexSet, to destination: Int) {
        let base = currentIndex + 1
        move(from: IndexSet(source.map { base + $0 }), to: base + destination)
    }

    /// Removes tracks from the stretch of the queue that comes after the current track.
    func removeUpNext(at offsets: IndexSet) {
        let base = currentIndex + 1
        removeQueueItems(at: IndexSet(offsets.map { base + $0 }))
    }

    func toggleShuffle() {
        setShuffle(!isShuffled)
    }

    /// Reshuffles the queue around the current track, or puts the original order back.
    func setShuffle(_ enabled: Bool) {
        guard enabled != isShuffled else { return }
        isShuffled = enabled
        guard !queue.isEmpty else { return }

        let currentID = currentTrack?.id
        if enabled {
            unshuffledOrder = queue
            let current = queue.indices.contains(currentIndex) ? [queue[currentIndex]] : []
            var rest = queue
            if queue.indices.contains(currentIndex) { rest.remove(at: currentIndex) }
            rest.shuffle()
            queue = current + rest
        } else {
            let ids = Set(queue.map(\.id))
            let restored = unshuffledOrder.filter { ids.contains($0.id) }
            queue = restored.isEmpty ? queue : restored
        }
        resyncCurrentIndex(preferring: currentID)
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        guard !queue.isEmpty else { return }
        let currentID = currentTrack?.id
        let valid = source.filter { queue.indices.contains($0) }
        guard !valid.isEmpty else { return }

        let moving = valid.map { queue[$0] }
        var insertIndex = destination - valid.filter { $0 < destination }.count
        for index in valid.sorted(by: >) {
            queue.remove(at: index)
        }
        insertIndex = min(max(insertIndex, 0), queue.count)
        queue.insert(contentsOf: moving, at: insertIndex)

        if !isShuffled { unshuffledOrder = queue }
        resyncCurrentIndex(preferring: currentID)
    }

    private func removeQueueItems(at offsets: IndexSet) {
        guard !queue.isEmpty, !offsets.isEmpty else { return }
        let currentID = currentTrack?.id
        var removedCurrent = false
        var newIndex = currentIndex
        var kept: [Track] = []
        kept.reserveCapacity(queue.count)

        for (index, track) in queue.enumerated() {
            if offsets.contains(index) {
                if track.id == currentID { removedCurrent = true }
                if index < currentIndex { newIndex -= 1 }
            } else {
                kept.append(track)
            }
        }
        guard kept.count != queue.count else { return }
        queue = kept

        if isShuffled {
            let ids = Set(queue.map(\.id))
            unshuffledOrder.removeAll { !ids.contains($0.id) }
        } else {
            unshuffledOrder = queue
        }

        if queue.isEmpty {
            currentIndex = 0
            stopPlayback()
        } else {
            currentIndex = min(max(newIndex, 0), queue.count - 1)
            if removedCurrent { stopPlayback() }
        }
    }

    private func resyncCurrentIndex(preferring id: Track.ID?) {
        guard !queue.isEmpty else {
            currentIndex = 0
            return
        }
        if let id, let index = queue.firstIndex(where: { $0.id == id }) {
            currentIndex = index
        } else {
            currentIndex = min(max(currentIndex, 0), queue.count - 1)
        }
    }

    private func stopPlayback() {
        player.stop()
        musicPlayer.stop()
        audioFile = nil
        seekBase = 0
        isPlaying = false
        endTimer?.invalidate()
        updateNowPlaying()
    }

    // MARK: - Internals

    private func start(track: Track, at time: TimeInterval) {
        lastError = nil
        if track.source == .mediaLibrary {
            startLibraryTrack(track, at: time)
            return
        }
        musicPlayer.stop()
        guard let url = track.audioURL else {
            lastError = "Couldn't open “\(track.title)”."
            isPlaying = false
            return
        }
        // A new song must not inherit the previous song's Music Haptics ISRC.
        currentISRC = nil
        do {
            let file = try AVAudioFile(forReading: url)
            if !nodesConnected {
                engine.connect(player, to: engine.mainMixerNode, format: file.processingFormat)
                nodesConnected = true
            } else {
                engine.disconnectNodeOutput(player)
                engine.connect(player, to: engine.mainMixerNode, format: file.processingFormat)
            }
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
            }
            installLevelTap()

            let sampleRate = file.processingFormat.sampleRate
            let startFrame = AVAudioFramePosition(time * sampleRate)
            let framesRemaining = AVAudioFrameCount(max(0, file.length - startFrame))
            guard framesRemaining > 0 else {
                advanceFromEnd()
                return
            }

            audioFile = file
            seekBase = time
            player.stop()
            player.scheduleSegment(
                file,
                startingFrame: startFrame,
                frameCount: framesRemaining,
                at: nil
            )
            player.play()
            isPlaying = true
            beginEndTimer()
            updateNowPlaying()
        } catch {
            lastError = error.localizedDescription
            isPlaying = false
        }
    }

    private func startLibraryTrack(_ track: Track, at time: TimeInterval) {
        // Media library URLs are ipod-library:// identifiers, not files. The
        // system player handles protected and cloud tracks using the user's
        // Music account without asking for an Apple Music developer token.
        let songs = MPMediaQuery.songs().items ?? []
        let item = songs.first {
            if let id = track.mediaLibraryID { return $0.persistentID == id }
            return $0.assetURL?.absoluteString == track.mediaLibraryURL
        }
        guard let item else {
            isPlaying = false
            lastError = "“\(track.title)” is no longer in your Music library."
            return
        }
        player.stop()
        audioFile = nil
        seekBase = 0
        currentISRC = nil
        musicPlayer.setQueue(with: MPMediaItemCollection(items: [item]))
        musicPlayer.prepareToPlay()
        if time > 0 { musicPlayer.currentPlaybackTime = time }
        musicPlayer.play()
        libraryStartTime = .now
        isPlaying = true
        beginEndTimer()
    }

    private func configureAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func installLevelTap() {
        guard !tapInstalled else { return }
        tapInstalled = true
        let mixer = engine.mainMixerNode
        let format = engine.outputNode.outputFormat(forBus: 0)
        let bridge = levelBridge
        mixer.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            guard let data = buffer.floatChannelData else { return }
            let frames = Int(buffer.frameLength)
            guard frames > 0 else { return }
            let channel = data[0]
            var sum: Float = 0
            for i in 0..<frames {
                sum += channel[i] * channel[i]
            }
            bridge.push(sqrtf(sum / Float(frames)))
        }
    }

    private func beginEndTimer() {
        endTimer?.invalidate()
        endTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.checkPlaybackEnd() }
        }
    }

    private func checkPlaybackEnd() {
        guard isPlaying, duration > 0 else { return }
        if currentTrack?.source == .mediaLibrary {
            if musicPlayer.playbackState == .stopped, Date.now.timeIntervalSince(libraryStartTime) > 3 {
                if currentTime >= duration - 1 {
                    advanceFromEnd()
                } else {
                    isPlaying = false
                    endTimer?.invalidate()
                    lastError = "Music couldn't play this song. Check that it's available in your Music library."
                }
                return
            }
        }
        if currentTime >= duration - 0.15 {
            advanceFromEnd()
        }
    }

    private func advanceFromEnd() {
        guard !queue.isEmpty else {
            stopPlayback()
            return
        }
        if repeatMode == .one {
            start(track: queue[currentIndex], at: 0)
            return
        }
        if autoplayNext, currentIndex + 1 < queue.count {
            currentIndex += 1
            start(track: queue[currentIndex], at: 0)
        } else if autoplayNext, repeatMode == .all {
            currentIndex = 0
            start(track: queue[currentIndex], at: 0)
        } else {
            isPlaying = false
            seekBase = 0
            endTimer?.invalidate()
            updateNowPlaying()
        }
    }

    /// Last ISRC published to Now Playing, so track changes can clear it.
    private var currentISRC: String? {
        didSet {
            if let currentISRC {
                nowPlayingInfo[MPNowPlayingInfoPropertyInternationalStandardRecordingCode] = currentISRC
            } else {
                nowPlayingInfo.removeValue(forKey: MPNowPlayingInfoPropertyInternationalStandardRecordingCode)
            }
        }
    }

    private var nowPlayingInfo: [String: Any] = [:]

    func publishISRC(_ isrc: String?) {
        currentISRC = isrc
        updateNowPlaying()
    }

    private func updateNowPlaying() {
        // The system Music player owns lock-screen metadata for its own songs.
        if currentTrack?.source == .mediaLibrary { return }
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            nowPlayingInfo = [:]
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: track.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let currentISRC {
            info[MPNowPlayingInfoPropertyInternationalStandardRecordingCode] = currentISRC
        }
        if let data = track.artworkData, let image = UIImage(data: data) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard self != nil else { return .commandFailed }
            Task { @MainActor [weak self] in self?.togglePlayPause() }
            return .success
        }
        center.playCommand.addTarget { [weak self] _ in
            guard self != nil else { return .commandFailed }
            Task { @MainActor [weak self] in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            guard self != nil else { return .commandFailed }
            Task { @MainActor [weak self] in self?.pause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            guard self != nil else { return .commandFailed }
            Task { @MainActor [weak self] in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            guard self != nil else { return .commandFailed }
            Task { @MainActor [weak self] in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard self != nil, let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor [weak self] in self?.seek(to: positionEvent.positionTime) }
            return .success
        }
    }
}
