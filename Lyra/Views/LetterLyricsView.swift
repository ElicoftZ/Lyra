//
//  LetterLyricsView.swift
//  Lyra
//

import SwiftUI

/// Persisted accent for the letter currently being sung.
enum LyricsHighlightColor: String, CaseIterable, Identifiable {
    case amber, mint, sky, rose

    var id: String { rawValue }

    var label: String {
        switch self {
        case .amber: return "Amber"
        case .mint: return "Mint"
        case .sky: return "Sky"
        case .rose: return "Rose"
        }
    }

    var color: Color {
        switch self {
        case .amber: return Color(red: 1.0, green: 0.71, blue: 0.34)
        case .mint: return Color(red: 0.35, green: 0.88, blue: 0.68)
        case .sky: return Color(red: 0.40, green: 0.72, blue: 1.0)
        case .rose: return Color(red: 1.0, green: 0.48, blue: 0.62)
        }
    }
}

/// A simple flow layout: wraps word-sized views like text, so each word can
/// be built out of per-letter `Text`s.
struct FlowLayout: Layout {
    var wordSpacing: CGFloat = 0
    var lineSpacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + wordSpacing
            lineHeight = max(lineHeight, size.height)
        }
        let width = maxWidth.isFinite ? maxWidth : x
        return CGSize(width: width, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > bounds.width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: .unspecified)
            x += size.width + wordSpacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// The currently sung line: every letter fills in as the singer reaches it,
/// with a soft amber glow on the letter being sung right now.
struct ActiveLetterLine: View {
    let line: LyricLine
    let time: TimeInterval
    @AppStorage("lyricsFontSize") private var fontSize = 30.0
    @AppStorage("lyricsGlowIntensity") private var glowIntensity = 0.55
    @AppStorage("lyricsHighlightColor") private var highlightColor: LyricsHighlightColor = .amber

    private func progress(in word: LyricWord, charIndex: Int, charCount: Int) -> Double {
        guard charCount > 0, word.end > word.start else {
            return time >= word.start ? 1 : 0
        }
        let span = word.end - word.start
        let t0 = word.start + span * Double(charIndex) / Double(charCount)
        let t1 = word.start + span * Double(charIndex + 1) / Double(charCount)
        if time <= t0 { return 0 }
        if time >= t1 { return 1 }
        return (time - t0) / (t1 - t0)
    }

    var body: some View {
        FlowLayout(wordSpacing: 7, lineSpacing: 4) {
            ForEach(line.words.indices, id: \.self) { index in
                let word = line.words[index]
                HStack(spacing: 0) {
                    ForEach(Array(word.text.enumerated()), id: \.offset) { offset, character in
                        let p = progress(in: word, charIndex: offset, charCount: word.text.count)
                        Text(String(character))
                            .font(.system(size: fontSize, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.16 + 0.84 * p))
                            .shadow(
                                color: highlightColor.color.opacity(p > 0 && p < 1 ? glowIntensity : 0),
                                radius: 7
                            )
                    }
                }
            }
        }
    }
}

struct LetterLyricsView: View {
    let lyrics: Lyrics
    @Environment(PlayerEngine.self) private var player
    @AppStorage("lyricsFontSize") private var fontSize = 30.0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { _ in
            let time = player.currentTime
            let activeIndex = activeLineIndex(at: time)
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 20) {
                            ForEach(lyrics.lines) { line in
                                lyricLine(
                                    line,
                                    isActive: line.id == activeIndex,
                                    activeIndex: activeIndex,
                                    at: time
                                )
                                    .id(line.id)
                                    .onTapGesture {
                                        if lyrics.isSynced { player.seek(to: line.start) }
                                    }
                            }
                        }
                        .padding(.horizontal, 26)
                        .padding(.top, geo.size.height * 0.42)
                        .padding(.bottom, geo.size.height * 0.5)
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: activeIndex) { _, newIndex in
                        guard lyrics.isSynced else { return }
                        withAnimation(.easeInOut(duration: 0.4)) {
                            proxy.scrollTo(max(newIndex, 0), anchor: .center)
                        }
                    }
                    .onAppear {
                        guard lyrics.isSynced else { return }
                        proxy.scrollTo(max(activeIndex, 0), anchor: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func lyricLine(_ line: LyricLine, isActive: Bool, activeIndex: Int, at time: TimeInterval) -> some View {
        if lyrics.isSynced, isActive {
            ActiveLetterLine(line: line, time: time)
        } else {
            Text(line.text)
                .font(.system(size: fontSize * 0.73, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(opacity(for: line.id, activeIndex: activeIndex)))
        }
    }

    private func opacity(for index: Int, activeIndex: Int) -> Double {
        guard lyrics.isSynced else { return 0.78 }
        if index < activeIndex { return 0.5 }
        return 0.26
    }

    private func activeLineIndex(at time: TimeInterval) -> Int {
        var index = -1
        guard lyrics.isSynced else { return index }
        for line in lyrics.lines where line.start <= time + 0.05 {
            index = line.id
        }
        return index
    }
}
