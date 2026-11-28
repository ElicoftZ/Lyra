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
                parts.append("\(skipped) already in your library.")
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
            let accessed = url.startAccessingSecurityScopedResource()
            // A false result can also mean an already-accessible local URL.
            // Let the actual copy report a permission error if access is denied.
            // Hold the scope through folder enumeration and copying. Never keep
            // the provider URL for playback after this method returns.
            let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? url.hasDirectoryPath
            let candidates: [URL]
            if isFolder {
                if let enumerator = FileManager.default.enumerator(
                    at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]
                ) {
                    candidates = enumerator.compactMap { $0 as? URL }
                        .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                } else {
                    candidates = []
                    report.failed.append("\(url.lastPathComponent) — Couldn't open folder.")
                }
            } else {
                candidates = [url]
            }

            for candidate in candidates {
                // Folder import ignores non-audio files, while single-file import
                // reports an error if the chosen file isn't playable.
                if isFolder && !Self.audioExtensions.contains(candidate.pathExtension.lowercased()) {
                    continue
                }
                do {
                    let localURL = try copyIntoLibrary(from: candidate)
                    do {
                        let track = try await makeTrack(
                            from: localURL,
                            fallbackTitle: candidate.deletingPathExtension().lastPathComponent
                        )
                        tracks.append(track)
                        report.added += 1
                    } catch {
                        try? FileManager.default.removeItem(at: localURL)
                        throw error
                    }
                } catch {
                    report.failed.append("\(candidate.lastPathComponent) — \(error.localizedDescription)")
                }
            }
            if accessed { url.stopAccessingSecurityScopedResource() }
        }

        if report.added > 0 { save() }
        return report
    }

    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "aac", "wav", "aif", "aiff", "caf", "flac", "alac", "mp4"
    ]

    private func copyIntoLibrary(from url: URL) throws -> URL {
        let pathExtension = url.pathExtension.isEmpty ? "audio" : url.pathExtension
        let destination = Track.musicDirectory
            .appendingPathComponent("\(UUID().uuidString).\(pathExtension)")

        do {
            try FileManager.default.copyItem(at: url, to: destination)
        } catch {
            // Some file providers expose a coordinated read rather than a copy.
            var coordinationError: NSError?
            var readError: Error?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
                do {
                    try FileManager.default.copyItem(at: readableURL, to: destination)
                } catch {
                    readError = error
                }
            }
            if let coordinationError { throw coordinationError }
            if let readError { throw readError }
        }
        return destination
    }

    private func makeTrack(from url: URL, fallbackTitle: String) async throws -> Track {
        // Don't show an imported song that the playback engine cannot open.
        let audioFile = try AVAudioFile(forReading: url)
        guard audioFile.length > 0, audioFile.processingFormat.sampleRate > 0 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let asset = AVURLAsset(url: url)
        let metadata = (try? await asset.load(.commonMetadata)) ?? []
        let duration = Double(audioFile.length) / audioFile.processingFormat.sampleRate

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
        var knownIDs = Set(tracks.compactMap(\.mediaLibraryID))
        var knownURLs = Set(tracks.compactMap(\.mediaLibraryURL))

        for item in mediaItems {
            let id = item.persistentID
            let url = item.assetURL?.absoluteString
            guard !knownIDs.contains(id), url.map({ !knownURLs.contains($0) }) ?? true else {
                report.skipped += 1
                continue
            }
            knownIDs.insert(id)
            if let url { knownURLs.insert(url) }

            let artworkData = item.artwork?
                .image(at: CGSize(width: 600, height: 600))?
                .pngData()
            tracks.append(Track(
                title: item.title ?? "Unknown Title",
                artist: item.artist ?? "Unknown Artist",
                album: item.albumTitle ?? "",
                duration: item.playbackDuration,
                source: .mediaLibrary,
                mediaLibraryURL: url,
                artworkData: artworkData,
                mediaLibraryID: id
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
