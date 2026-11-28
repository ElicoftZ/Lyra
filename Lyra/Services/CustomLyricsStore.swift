//
//  CustomLyricsStore.swift
//  Lyra
//

import Foundation
import Observation

/// Lyrics the user pasted for a track, and the timing offset they set for it.
/// Saved in the app's documents, so they survive relaunches.
@MainActor
@Observable
final class CustomLyricsStore {
    struct Entry: Codable, Equatable {
        var text: String?
        var offset: TimeInterval = 0
    }

    private(set) var entries: [String: Entry] = [:]
    /// Bumped whenever something is saved, so views know to reload lyrics.
    private(set) var revision = 0

    private var archiveURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("custom-lyrics.json")
    }

    func load() {
        guard let data = try? Data(contentsOf: archiveURL),
              let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) else { return }
        entries = decoded
    }

    func text(for track: Track) -> String? {
        entries[track.id.uuidString]?.text
    }

    func hasCustomText(for track: Track) -> Bool {
        text(for: track) != nil
    }

    func offset(for track: Track) -> TimeInterval {
        entries[track.id.uuidString]?.offset ?? 0
    }

    func save(text: String, offset: TimeInterval, for track: Track) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = track.id.uuidString
        if trimmed.isEmpty, abs(offset) < 0.05 {
            entries.removeValue(forKey: key)
        } else {
            entries[key] = Entry(text: trimmed.isEmpty ? nil : trimmed, offset: offset)
        }
        persist()
    }

    /// Drops the pasted text so the fetched lyrics come back, keeping the offset.
    func removeCustomText(for track: Track) {
        let key = track.id.uuidString
        guard var entry = entries[key] else { return }
        entry.text = nil
        if abs(entry.offset) < 0.05 {
            entries.removeValue(forKey: key)
        } else {
            entries[key] = entry
        }
        persist()
    }

    private func persist() {
        revision += 1
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: archiveURL, options: .atomic)
        }
    }
}
