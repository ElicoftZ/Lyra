//
//  LibraryStore.swift
//  Lyra
//

import AVFoundation
import Foundation
import MediaPlayer
import Observation
import UIKit

@MainActor
@Observable
final class LibraryStore {
    /// What an import actually did, so the UI can explain partial results
    /// instead of dropping files or songs without a word.
    struct ImportReport {
        var added = 0
        var skipped = 0
        var failed: [String] = []

        var message: String? {
            var parts: [String] = []
            if added > 0 {
                parts.append("Added \(added) song\(added == 1 ? "" : "s").")
            }
            if skipped > 0 {
                parts.append(
                    "\(skipped) couldn't be added. Songs from Apple Music, and songs in your "
                    + "library that were never downloaded to this iPhone, have no audio file "
                    + "Lyra can play."
                )
            }
            if !failed.isEmpty {
                parts.append("Couldn't read:\n" + failed.joined(separator: "\n"))
            }
            return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
        }
    }

    private(set) var tracks: [Track] = []
    private(set) var isImporting = false

    private var archiveURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("library.json")
    }

    func load() {
        ensureMusicDirectory()
        if let data = try? Data(contentsOf: archiveURL),
           let decoded = try? JSONDecoder().decode([Track].self, from: data) {
            tracks = decoded
        }
    }

    private func ensureMusicDirectory() {
        try? FileManager.default.createDirectory(
            at: Track.musicDirectory,
            withIntermediateDirectories: true
        )
    }

    // MARK: - Files

    func importFiles(at urls: [URL]) async -> ImportReport {
        isImporting = true
        defer { isImporting = false }

        ensureMusicDirectory()
        var report = ImportReport()

        for url in urls {
            do {
                let localURL = try copyIntoLibrary(from: url)
                let track = await makeTrack(
                    from: localURL,
                    fallbackTitle: url.deletingPathExtension().lastPathComponent
                )
                tracks.append(track)
                report.added += 1
            } catch {
                report.failed.append("\(url.lastPathComponent) — \(error.localizedDescription)")
            }
        }

        if report.added > 0 { save() }
        return report
    }

    private func copyIntoLibrary(from url: URL) throws -> URL {
        let pathExtension = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
        let destination = Track.musicDirectory
            .appendingPathComponent("\(UUID().uuidString).\(pathExtension)")

        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        do {
            try FileManager.default.copyItem(at: url, to: destination)
        } catch {
            // iCloud Drive and third party file providers sometimes refuse a
            // plain copy but do hand over the bytes, so read and write instead.
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            try data.write(to: destination, options: .atomic)
        }
        return destination
    }

    private func makeTrack(from url: URL, fallbackTitle: String) async -> Track {
        let asset = AVURLAsset(url: url)
        let metadata = (try? await asset.load(.commonMetadata)) ?? []
        let duration = ((try? await asset.load(.duration))?.seconds) ?? 0

        func tagged(_ key: String) async -> String? {
            guard let item = metadata.first(where: { $0.commonKey?.rawValue == key }) else { return nil }
            let value: String? = try? await item.load(.stringValue)
            return value
        }

        let title = await tagged("title") ?? fallbackTitle
        let artist = await tagged("artist") ?? "Unknown Artist"
        let album = await tagged("album") ?? ""
        let artworkData: Data?
        if let artwork = metadata.first(where: { $0.commonKey?.rawValue == "artwork" }) {
            artworkData = try? await artwork.load(.dataValue)
        } else {
            artworkData = nil
        }

        return Track(
            title: title,
            artist: artist,
            album: album,
            duration: max(0, duration),
            source: .imported,
            storedFileName: url.lastPathComponent,
            artworkData: artworkData
        )
    }

    // MARK: - Media library

    func add(mediaItems: [MPMediaItem]) -> ImportReport {
        var report = ImportReport()
        var knownURLs = Set(tracks.compactMap(\.mediaLibraryURL))

        for item in mediaItems {
            // A protected (Apple Music) song, or one that was never downloaded,
            // has no asset URL — there is nothing on disk to play.
            guard let url = item.assetURL else {
                report.skipped += 1
                continue
            }
            guard !knownURLs.contains(url.absoluteString) else {
                report.skipped += 1
                continue
            }
            knownURLs.insert(url.absoluteString)

            let artworkData = item.artwork?
                .image(at: CGSize(width: 600, height: 600))?
                .pngData()
            tracks.append(Track(
                title: item.title ?? "Unknown Title",
                artist: item.artist ?? "Unknown Artist",
                album: item.albumTitle ?? "",
                duration: item.playbackDuration,
                source: .mediaLibrary,
                mediaLibraryURL: url.absoluteString,
                artworkData: artworkData
            ))
            report.added += 1
        }

        if report.added > 0 { save() }
        return report
    }

    func remove(at offsets: IndexSet) {
        for index in offsets {
            let track = tracks[index]
            if let name = track.storedFileName {
                try? FileManager.default.removeItem(at: Track.musicDirectory.appendingPathComponent(name))
            }
            tracks.remove(at: index)
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tracks) {
            try? data.write(to: archiveURL, options: .atomic)
        }
    }
}
