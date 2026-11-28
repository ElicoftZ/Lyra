//
//  SongIdentifier.swift
//  Lyra
//

import AVFoundation
import Foundation
import ShazamKit

/// Identifies songs so iOS 18 Music Haptics can find Apple's haptic track.
/// The app supplies an ISRC to Now Playing; the system plays the haptics.
@MainActor
@Observable
final class SongIdentifier {
    private unowned var player: PlayerEngine?
    /// ISRCs the user has attached to tracks, keyed by track id string.
    private(set) var overrides: [String: String] = [:]

    private var cache: [String: String?] = [:]
    private var lookupTask: Task<Void, Never>?

    private var overridesURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("isrc-overrides.json")
    }

    init() { load() }

    func bind(to player: PlayerEngine) { self.player = player }

    func isrc(for track: Track) -> String? {
        if let override = overrides[track.id.uuidString] { return override }
        return cache[track.id.uuidString] ?? nil
    }

    func setOverride(_ isrc: String, for track: Track) {
        let cleaned = isrc.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleaned.isEmpty else { return }
        overrides[track.id.uuidString] = cleaned
        cache[track.id.uuidString] = cleaned
        save()
    }

    /// Runs when a new track starts. Metadata ISRC → free Deezer lookup →
    /// on-device ShazamKit custom-catalog match → built-in Shazam catalog.
    func identify(_ track: Track) async {
        lookupTask?.cancel()
        if let known = isrc(for: track) {
            publish(known, for: track)
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            var found: String?
            if let embedded = await Self.embeddedISRC(track) {
                found = embedded
            } else if let fetched = await Self.lookupISRC(title: track.title, artist: track.artist) {
                found = fetched
            } else if let recognized = await Self.shazamISRC(track) {
                found = recognized
            }
            guard !Task.isCancelled else { return }
            self.cache[track.id.uuidString] = found
            if let found { self.publish(found, for: track) }
        }
        lookupTask = task
        await task.value
    }

    /// Publishes the ISRC in Now Playing so iOS 18 Music Haptics can match it.
    func publish(_ isrc: String?, for track: Track) {
        player?.publishISRC(isrc)
    }

    // MARK: - Sources

    /// Reads a song's own ISRC tag from an imported file, if present.
    private static func embeddedISRC(_ track: Track) async -> String? {
        guard let url = track.audioURL else { return nil }
        let metadata = (try? await AVURLAsset(url: url).load(.commonMetadata)) ?? []
        for item in metadata where item.identifier?.rawValue == "isrc" {
            if let value = try? await item.load(.value) as? String {
                let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if !cleaned.isEmpty { return cleaned }
            }
        }
        return nil
    }

    /// Free, key-less Deezer search: exact title/artist first, then a looser query.
    private static func lookupISRC(title: String, artist: String) async -> String? {
        for query in ["artist:\"\(artist)\" track:\"\(title)\"", "\(artist) \(title)"] {
            guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let url = URL(string: "https://api.deezer.com/search?q=\(encoded)&limit=5"),
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONDecoder().decode(DeezerResponse.self, from: jsonSafe(data)),
                  let match = json.data.first else { continue }
            if let isrc = match.isrc, !isrc.isEmpty { return isrc.uppercased() }
        }
        return nil
    }

    /// On-device fallback: ShazamKit can identify a known song from the file itself.
    private static func shazamISRC(_ track: Track) async -> String? {
        guard let url = track.audioURL else { return nil }
        do {
            let signature = try await SHSignatureGenerator.signature(from: AVURLAsset(url: url))
            let session = SHSession()
            switch await session.result(from: signature) {
            case .match(let match):
                return match.mediaItems.first?.isrc
            case .noMatch, .error:
                return nil
            }
        } catch {
            return nil
        }
    }

    /// Deezer occasionally returns control characters in titles; strip them.
    private static func jsonSafe(_ data: Data) -> Data {
        var bytes = [UInt8](data)
        bytes = bytes.filter { $0 >= 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }
        return Data(bytes)
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: overridesURL),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        overrides = decoded
    }

    private func save() {
        try? JSONEncoder().encode(overrides).write(to: overridesURL)
    }
}

private struct DeezerResponse: Decodable {
    struct Item: Decodable { let isrc: String? }
    let data: [Item]
}
