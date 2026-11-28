//
//  YouTubeFinder.swift
//  Lyra
//

import Foundation

enum YouTubeFinder {
    /// Finds the official video for a track on YouTube (free, no API key)
    /// by scraping the top search result's video id.
    static func findVideoID(for track: Track) async -> String? {
        let cleaned = LRCLIBClient.cleanedTitle(track.title)
        let query = "\(track.artist) \(cleaned) official video"
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "https://www.youtube.com/results?search_query=\(query)") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148",
            forHTTPHeaderField: "User-Agent"
        )
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let html = String(data: data, encoding: .utf8) else { return nil }

        let pattern = "\"videoId\":\"([A-Za-z0-9_-]{11})\""
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return nil }
        return String(html[range])
    }
}
