//
//  MusicHaptics.swift
//  Lyra
//

import Foundation
import MediaAccessibility
import Observation
import UIKit

/// iOS 18 Music Haptics: the system plays Apple's haptic track for a known
/// song once the app publishes its ISRC in Now Playing. This class observes
/// the user's system setting and Apple's haptic-track availability, and uses
/// UIKit feedback only as a light beat tick when Apple has no track.
@MainActor
@Observable
final class MusicHaptics {
    private let system = MAMusicHapticsManager.shared
    private var observer: (any NSObjectProtocol)?
    private var statusObserver: (any NSCopying)?
    private var timer: Timer?
    private var levelSource: (() -> Float)?
    private var previousLevel: Float = 0
    private var lastFireTime: CFAbsoluteTime = 0

    /// True when the user turned Music Haptics on in Accessibility.
    private(set) var isSystemActive = MAMusicHapticsManager.shared.isActive
    /// Whether Apple has a haptic track for the current song's ISRC.
    private(set) var trackAvailable = false
    /// True when Apple's system feature is driving haptics for this song.
    private(set) var isSystemPlaying = false

    var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: "hapticsEnabled")
    }

    var statusLabel: String {
        guard isSystemActive else { return "Off in Accessibility settings" }
        if trackAvailable { return "Apple haptic track available" }
        return "No Apple track for this song"
    }

    init() {
        UserDefaults.standard.register(defaults: [
            "hapticsEnabled": true,
            "videoEnabled": true,
            "autoplayNext": true,
        ])
        let center = NotificationCenter.default
        observer = center.addObserver(
            forName: MAMusicHapticsManager.activeStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.isSystemActive = MAMusicHapticsManager.shared.isActive }
        }
        statusObserver = system.addStatusObserver { [weak self] _, isPlaying in
            Task { @MainActor [weak self] in self?.isSystemPlaying = isPlaying }
        }
    }

    /// Called when a song's ISRC is known. iOS 18 checks Apple's catalog.
    func checkTrack(isrc: String?) {
        guard let isrc else {
            trackAvailable = false
            return
        }
        Task { [weak self] in
            let available = await MAMusicHapticsManager.shared.isHapticTrackAvailable(forMediaMatching: isrc)
            guard !Task.isCancelled else { return }
            self?.trackAvailable = available
        }
    }

    func startPolling(levelSource: @escaping () -> Float) {
        self.levelSource = levelSource
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
        previousLevel = 0
    }

    // MARK: - Internals

    private func tick() {
        // Apple's system owns the haptics when a track exists; don't double up.
        guard isEnabled, isSystemActive, !trackAvailable, !isSystemPlaying else { return }
        let raw = levelSource?() ?? 0
        let level = min(1, raw * 4)
        defer { previousLevel = level }

        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastFireTime > 0.09 else { return }
        guard level > 0.14, level > previousLevel * 1.35 + 0.02 else { return }

        lastFireTime = now
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred(intensity: CGFloat(min(1, level)))
    }
}
