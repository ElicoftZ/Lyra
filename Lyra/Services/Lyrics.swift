//
//  Lyrics.swift
//  Lyra
//

import Foundation

struct LyricWord: Hashable {
    let start: TimeInterval
    let end: TimeInterval
    let text: String
}

struct LyricLine: Identifiable, Hashable {
    let id: Int
    let start: TimeInterval
    let end: TimeInterval
    let words: [LyricWord]

    var text: String {
        words.map(\.text).joined(separator: " ")
    }
}

struct Lyrics {
    let lines: [LyricLine]
    let isSynced: Bool
    let attribution: String

    static let empty = Lyrics(lines: [], isSynced: false, attribution: "")
}

extension Lyrics {
    /// Moves every timestamp by `offset` seconds, so the letters light up
    /// earlier or later than the file says.
    func shifted(by offset: TimeInterval) -> Lyrics {
        guard isSynced, offset != 0, !lines.isEmpty else { return self }
        let shiftedLines = lines.map { line in
            LyricLine(
                id: line.id,
                start: line.start + offset,
                end: line.end + offset,
                words: line.words.map {
                    LyricWord(start: $0.start + offset, end: $0.end + offset, text: $0.text)
                }
            )
        }
        return Lyrics(lines: shiftedLines, isSynced: isSynced, attribution: attribution)
    }
}

enum LyricsParser {
    /// Parses LRC-formatted lyrics. Every word receives a synthesized time
    /// window, weighted by its length, so letters can light up one by one.
    static func parse(lrc: String, trackDuration: TimeInterval, attribution: String = "LRCLIB") -> Lyrics {
        var entries: [(time: TimeInterval, text: String)] = []
        var plain: [String] = []
        let pattern = "\\[(\\d{1,3}):(\\d{1,2}(?:[.:]\\d{1,3})?)\\]"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return .empty }

        for rawLine in lrc.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let range = NSRange(line.startIndex..., in: line)
            let matches = regex.matches(in: line, range: range)

            if matches.isEmpty {
                if line.hasPrefix("[") { continue } // metadata tags like [ti:], [ar:]
                plain.append(line)
                continue
            }

            let upperBound = matches[matches.count - 1].range.upperBound
            let textStart = line.index(
                line.startIndex,
                offsetBy: upperBound,
                limitedBy: line.endIndex
            ) ?? line.endIndex
            let text = String(line[textStart...]).trimmingCharacters(in: .whitespaces)

            for match in matches {
                guard let minutesRange = Range(match.range(at: 1), in: line),
                      let secondsRange = Range(match.range(at: 2), in: line) else { continue }
                let minutes = Double(line[minutesRange]) ?? 0
                let secondsAndFraction = String(line[secondsRange])
                let parts = secondsAndFraction.split { $0 == "." || $0 == ":" }
                let seconds = Double(parts.first ?? "0") ?? 0
                let fraction = parts.count > 1 ? (Double("0." + parts[1]) ?? 0) : 0
                entries.append((minutes * 60 + seconds + fraction, text))
            }
        }

        guard !entries.isEmpty else {
            let lines = plain.enumerated().compactMap { index, text -> LyricLine? in
                guard !text.isEmpty else { return nil }
                return LyricLine(
                    id: index,
                    start: 0,
                    end: 0,
                    words: [LyricWord(start: 0, end: 0, text: text)]
                )
            }
            return Lyrics(lines: lines, isSynced: false, attribution: attribution)
        }

        entries.sort { $0.time < $1.time }

        var lines: [LyricLine] = []
        for (index, entry) in entries.enumerated() {
            let nextTime = index + 1 < entries.count
                ? entries[index + 1].time
                : max(trackDuration, entry.time + 6)
            let end = min(max(entry.time + 1, nextTime), entry.time + 12)
            lines.append(LyricLine(
                id: index,
                start: entry.time,
                end: end,
                words: words(in: entry.text, start: entry.time, end: end)
            ))
        }
        return Lyrics(lines: lines, isSynced: true, attribution: attribution)
    }

    static func words(in text: String, start: TimeInterval, end: TimeInterval) -> [LyricWord] {
        let tokens = text.split(separator: " ", omittingEmptySubsequences: true)
        guard !tokens.isEmpty else { return [] }
        let weights = tokens.map { Double($0.count) + 1.2 }
        let total = weights.reduce(0, +)
        let span = max(end - start, 0.2)

        var cursor = start
        var result: [LyricWord] = []
        for (token, weight) in zip(tokens, weights) {
            let duration = span * weight / total
            result.append(LyricWord(start: cursor, end: cursor + duration, text: String(token)))
            cursor += duration
        }
        return result
    }
}
