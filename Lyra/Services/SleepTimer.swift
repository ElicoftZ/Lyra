//
//  SleepTimer.swift
//  Lyra
//

import Foundation
import Observation

/// Countdown state for the sleep timer. Owned by the app so it survives tab switches.
@MainActor
@Observable
final class SleepTimer {
    static let options: [TimeInterval] = [0, 300, 600, 900, 1800, 3600]

    /// Remaining seconds until silence; nil when the timer is off.
    private(set) var remaining: TimeInterval?
    /// Shown briefly after the timer stops playback.
    private(set) var didFinish = false

    private var endDate: Date?
    private var tickTimer: Timer?
    private var fadeTimer: Timer?
    private var fadeStart: Date?
    private var onExpiry: (() -> Void)?
    private var onFade: ((Double) -> Void)?

    func label(_ seconds: TimeInterval) -> String {
        seconds >= 3600 ? "\(Int(seconds / 3600))h" : "\(Int(seconds / 60))m"
    }

    var title: String {
        guard let remaining else { return "Timer" }
        let total = Int(remaining.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Selects a duration from `Self.options`; 0 turns the timer off.
    func set(_ seconds: TimeInterval, onExpiry: @escaping () -> Void, onFade: @escaping (Double) -> Void) {
        self.onExpiry = onExpiry
        self.onFade = onFade
        didFinish = false
        // If a fade was under way, put the volume back before dropping the callback.
        if fadeStart != nil { onFade(1.0) }
        cancelFade()
        tickTimer?.invalidate()
        tickTimer = nil
        endDate = nil
        fadeStart = nil

        guard seconds > 0 else {
            remaining = nil
            return
        }
        endDate = Date().addingTimeInterval(seconds)
        remaining = seconds
        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
    }

    /// Manual pause (or stopping playback) cancels the timer.
    func cancel() {
        guard remaining != nil else { return }
        set(0, onExpiry: {}, onFade: { _ in })
    }

    /// Clears the one-shot expiry flag after it has been shown.
    func clearFinish() {
        didFinish = false
    }

    private func tick() {
        guard let endDate else { return }
        let left = endDate.timeIntervalSinceNow
        if left > 5 {
            remaining = left
            return
        }
        // Begin the 5-second fade only once.
        remaining = max(0, left)
        if fadeStart == nil {
            fadeStart = Date()
            fadeTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.fadeStep() }
            }
        }
    }

    private func fadeStep() {
        guard let fadeStart else { return }
        let progress = min(1, Date().timeIntervalSince(fadeStart) / 5.0)
        onFade?(1.0 - progress)
        if progress >= 1 { finish() }
    }

    private func finish() {
        tickTimer?.invalidate()
        tickTimer = nil
        cancelFade()
        // Mark finished before pausing so the manual-pause observer leaves it alone.
        endDate = nil
        remaining = nil
        didFinish = true
        let action = onExpiry
        onExpiry = nil
        onFade = nil
        action?()
    }

    private func cancelFade() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        fadeStart = nil
    }
}
