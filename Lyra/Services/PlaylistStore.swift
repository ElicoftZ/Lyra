//
//  PlaylistStore.swift
//  Lyra
//

import Foundation
import Observation

/// Named playlists of library tracks, saved next to the library itself.
@MainActor
@Observable
final class PlaylistStore {
    private(set) var playlists: [Playlist] = []

    private var archiveURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("playlists.json")
    }

    func load() {
        guard let data = try? Data(contentsOf: archiveURL),
              let decoded = try? JSONDecoder().decode([Playlist].self, from: data) else { return }
        playlists = decoded
    }

    // MARK: - Playlists

    @discardableResult
    func create(named name: String) -> Playlist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let playlist = Playlist(name: trimmed.isEmpty ? "New Playlist" : trimmed)
        playlists.append(playlist)
        save()
        return playlist
    }

    func delete(_ playlist: Playlist) {
        playlists.removeAll { $0.id == playlist.id }
        save()
    }

    func delete(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where playlists.indices.contains(index) {
            playlists.remove(at: index)
        }
        save()
    }

    // MARK: - Songs

    /// The playlist's tracks, in order, skipping any the library no longer has.
    func tracks(of playlistID: UUID, in library: LibraryStore) -> [Track] {
        guard let playlist = playlists.first(where: { $0.id == playlistID }) else { return [] }
        return playlist.trackIDs.compactMap { id in
            library.tracks.first { $0.id == id }
        }
    }

    func add(_ track: Track, to playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        guard !playlists[index].trackIDs.contains(track.id) else { return }
        playlists[index].trackIDs.append(track.id)
        save()
    }

    func removeTracks(at offsets: IndexSet, from playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        for offset in offsets.sorted(by: >) where playlists[index].trackIDs.indices.contains(offset) {
            playlists[index].trackIDs.remove(at: offset)
        }
        save()
    }

    func moveTracks(from source: IndexSet, to destination: Int, in playlistID: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        playlists[index].trackIDs = moved(playlists[index].trackIDs, from: source, to: destination)
        save()
    }

    /// Drops references to tracks that are no longer in the library.
    func prune(_ playlistID: UUID, keeping validIDs: Set<UUID>) {
        guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        let kept = playlists[index].trackIDs.filter { validIDs.contains($0) }
        guard kept.count != playlists[index].trackIDs.count else { return }
        playlists[index].trackIDs = kept
        save()
    }

    // MARK: - Helpers

    private func moved<T>(_ items: [T], from source: IndexSet, to destination: Int) -> [T] {
        let moving = source.sorted().compactMap { items.indices.contains($0) ? items[$0] : nil }
        guard !moving.isEmpty else { return items }
        var result = items
        for index in source.sorted(by: >) where result.indices.contains(index) {
            result.remove(at: index)
        }
        let insertIndex = min(max(destination - source.filter { $0 < destination }.count, 0), result.count)
        result.insert(contentsOf: moving, at: insertIndex)
        return result
    }

    private func save() {
        if let data = try? JSONEncoder().encode(playlists) {
            try? data.write(to: archiveURL, options: .atomic)
        }
    }
}
