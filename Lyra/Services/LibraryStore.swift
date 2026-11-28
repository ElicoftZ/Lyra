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
    private(set) var tracks: [Track] = []
    private(set) var isImporting = false

    private var archiveURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("library.json")
    }

    func load() {
        try? FileManager.default.createDirectory(at: Track.musicDirectory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: archiveURL),
           let decoded = try? JSONDecoder().decode([Track].self, from: data) {
            tracks = decoded
        }
    }

    func importFiles(at urls: [URL]) async throws {
        isImporting = true
        defer { isImporting = false }

        for url in urls {
            guard url.isFileURL else { continue }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }

            let pathExtension = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
            let destination = Track.musicDirectory
                .appendingPathComponent("\(UUID().uuidString).\(pathExtension)")
            try FileManager.default.copyItem(at: url, to: destination)

            let asset = AVURLAsset(url: destination)
            let metadata = (try? await asset.load(.commonMetadata)) ?? []
            let duration = ((try? await asset.load(.duration))?.seconds) ?? 0

            func tagged(_ key: String) async -> String? {
                guard let item = metadata.first(where: { $0.commonKey?.rawValue == key }) else { return nil }
                let value: String? = try? await item.load(.stringValue)
                return value
            }
            let title = await tagged("title") ?? url.deletingPathExtension().lastPathComponent
            let artist = await tagged("artist") ?? "Unknown Artist"
            let album = await tagged("album") ?? ""
            let artworkData: Data?
            if let artwork = metadata.first(where: { $0.commonKey?.rawValue == "artwork" }) {
                artworkData = try? await artwork.load(.dataValue)
            } else {
                artworkData = nil
            }

            tracks.append(Track(
                title: title,
                artist: artist,
                album: album,
                duration: max(0, duration),
                source: .imported,
                storedFileName: destination.lastPathComponent,
                artworkData: artworkData
            ))
        }
        save()
    }

    func add(mediaItems: [MPMediaItem]) {
        for item in mediaItems {
            guard item.mediaType == .music, let url = item.assetURL else { continue }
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
        }
        save()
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
