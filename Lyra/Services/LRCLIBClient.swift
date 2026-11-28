//
//  LRCLIBClient.swift
//  Lyra
//

import Foundation

private struct LRCLIBRecord: Decodable {
    let trackName: String
    let artistName: String
    let duration: Double
    let instrumental: Bool
    let plainLyrics: String?
    let syncedLyrics: String?
}

/// Free, keyless lyrics from LRCLIB (https://lrclib.net).
struct LRCLIBClient {
    static let shared = LRCLIBClient()

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpAdditionalHeaders = ["User-Agent": "Lyra v1.0 (iOS)"]
        return URLSession(configuration: configuration)
    }()

    private let baseURL = URL(string: "https://lrclib.net")!

    func lyrics(for track: Track) async -> Lyrics {
        if let cached = loadCached(track) { return cached }

        let cleanedTitle = Self.cleanedTitle(track.title)
        let artist = track.artist == "Unknown Artist" ? track.artist : track.artist

        // 1. Exact match by track signature (duration tightens the match).
        var query: [URLQueryItem] = [
            URLQueryItem(name: "track_name", value: cleanedTitle),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        if track.duration > 0 {
            query.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))))
        }
        var components = URLComponents(
            url: baseURL.appendingPathComponent("api/get"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = query

        if let record = await record(from: components?.url) {
            let parsed = makeLyrics(from: record, trackDuration: track.duration)
            if !parsed.lines.isEmpty {
                cache(parsed, for: track)
                return parsed
            }
        }

        // 2. Free-text search fallback.
        var searchComponents = URLComponents(
            url: baseURL.appendingPathComponent("api/search"),
            resolvingAgainstBaseURL: false
        )
        searchComponents?.queryItems = [
            URLQueryItem(name: "q", value: "\(artist) \(cleanedTitle)".trimmingCharacters(in: .whitespaces))
        ]

        if let records = await records(from: searchComponents?.url) {
            for record in records where record.syncedLyrics != nil {
                let parsed = makeLyrics(from: record, trackDuration: track.duration)
                if !parsed.lines.isEmpty {
                    cache(parsed, for: track)
                    return parsed
                }
            }
            if let first = records.first {
                let parsed = makeLyrics(from: first, trackDuration: track.duration)
                if !parsed.lines.isEmpty {
                    cache(parsed, for: track)
                    return parsed
                }
            }
        }

        return .empty
    }

    // MARK: - Helpers

    private func record(from url: URL?) async -> LRCLIBRecord? {
        guard let url else { return nil }
        guard let (data, _) = try? await Self.session.data(from: url) else { return nil }
        return try? JSONDecoder().decode(LRCLIBRecord.self, from: data)
    }

    private func records(from url: URL?) async -> [LRCLIBRecord]? {
        guard let url else { return nil }
        guard let (data, _) = try? await Self.session.data(from: url) else { return nil }
        return try? JSONDecoder().decode([LRCLIBRecord].self, from: data)
    }

    private func makeLyrics(from record: LRCLIBRecord, trackDuration: TimeInterval) -> Lyrics {
        if record.instrumental {
            let span = max(trackDuration, record.duration, 5)
            let line = LyricLine(
                id: 0,
                start: 0,
                end: span,
                words: [LyricWord(start: 0, end: span, text: "♪ Instrumental ♪")]
            )
            return Lyrics(lines: [line], isSynced: true, attribution: "LRCLIB")
        }
        if let synced = record.syncedLyrics, !synced.isEmpty {
            return LyricsParser.parse(
                lrc: synced,
                trackDuration: trackDuration > 0 ? trackDuration : record.duration
            )
        }
        if let plain = record.plainLyrics, !plain.isEmpty {
            let lines = plain.components(separatedBy: .newlines).enumerated().compactMap { index, text -> LyricLine? in
                guard !text.isEmpty else { return nil }
                return LyricLine(
                    id: index,
                    start: 0,
                    end: 0,
                    words: [LyricWord(start: 0, end: 0, text: text)]
                )
            }
            return Lyrics(lines: lines, isSynced: false, attribution: "LRCLIB")
        }
        return .empty
    }

    /// Strips qualifiers like "(Official Video)", "feat. …" and "- Remastered 2011"
    /// so lyric lookups match the database.
    static func cleanedTitle(_ raw: String) -> String {
        var title = raw
        if let range = title.range(of: "\\s*[(\\[].*?[)\\]]\\s*$", options: .regularExpression) {
            title = title.replacingCharacters(in: range, with: "")
        }
        if let range = title.range(of: "\\s*(feat\\.|ft\\.|featuring)\\s+.*$", options: [.regularExpression, .caseInsensitive]) {
            title = title.replacingCharacters(in: range, with: "")
        }
        if let range = title.range(of: "\\s-\\s.*(remaster|version|edit|mix|live|mono|stereo).*", options: [.regularExpression, .caseInsensitive]) {
            title = title.replacingCharacters(in: range, with: "")
        }
        return title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Cache

    private func cacheURL(_ track: Track) -> URL {
        let directory = FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("\(track.id.uuidString).lrc")
    }

    private func cache(_ lyrics: Lyrics, for track: Track) {
        guard lyrics.isSynced, !lyrics.lines.isEmpty else { return }
        let serialized = lyrics.lines.map { line -> String in
            let minutes = Int(line.start) / 60
            let seconds = Int(line.start) % 60
            let hundredths = Int((line.start - floor(line.start)) * 100)
            return String(format: "[%02d:%02d.%02d] %@", minutes, seconds, hundredths, line.text)
        }.joined(separator: "\n")
        try? serialized.data(using: .utf8)?.write(to: cacheURL(track))
    }

    private func loadCached(_ track: Track) -> Lyrics? {
        guard let data = try? Data(contentsOf: cacheURL(track)),
              let lrc = String(data: data, encoding: .utf8) else { return nil }
        let parsed = LyricsParser.parse(lrc: lrc, trackDuration: track.duration)
        guard !parsed.lines.isEmpty else { return nil }
        return Lyrics(lines: parsed.lines, isSynced: parsed.isSynced, attribution: "LRCLIB")
    }
}
