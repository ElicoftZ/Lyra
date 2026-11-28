//
//  NowPlayingView.swift
//  Lyra
//

import SwiftUI
import UIKit

struct NowPlayingView: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(CustomLyricsStore.self) private var customLyrics
    @Environment(SleepTimer.self) private var sleepTimer
    @AppStorage("videoEnabled") private var videoEnabled = true
    @AppStorage("lyricsFontSize") private var lyricsFontSize = 30.0

    @State private var mode: Mode = .artwork
    @State private var lyrics = Lyrics.empty
    @State private var isLoadingLyrics = false
    @State private var scrubPosition: Double?
    @State private var controlTap = 0
    @State private var toggleTap = 0
    @State private var showQueue = false
    @State private var showLyricsEditor = false
    @State private var videoPosition: CGPoint?
    @State private var videoExpanded = false
    @State private var showSleepTimer = false
    @State private var sleepToast = false

    private enum Mode {
        case artwork
        case lyrics
        case video
    }

    var body: some View {
        Group {
            if let track = player.currentTrack {
                content(for: track)
                    .task(id: track.id) { await loadLyrics(for: track) }
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
        .overlay { floatingVideoLayer }
        .overlay(alignment: .top) {
            if sleepToast {
                Text("Sleep timer ended — playback paused")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: .capsule)
                    .padding(.top, 70)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.35), value: mode)
        .animation(.snappy, value: sleepToast)
        .onChange(of: sleepTimer.didFinish) { _, finished in
            guard finished else { return }
            sleepToast = true
            Task {
                try? await Task.sleep(for: .seconds(3))
                sleepToast = false
                sleepTimer.clearFinish()
            }
        }
        .onChange(of: customLyrics.revision) { _, _ in
            guard let track = player.currentTrack else { return }
            Task { await loadLyrics(for: track, quietly: true) }
        }
        .onChange(of: player.isPlaying) { _, isPlaying in
            if isPlaying { player.setFadeVolume(1.0) }
        }
        .sheet(isPresented: $showQueue) {
            UpNextView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
                .presentationCornerRadius(36)
        }
    }

    // MARK: - Content

    private func content(for track: Track) -> some View {
        VStack(spacing: 16) {
            topBar
            Spacer(minLength: 8)
            Group {
                switch mode {
                case .artwork: artworkSection(for: track)
                case .lyrics: lyricsSection(for: track)
                case .video: videoBackdrop(for: track)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            scrubber
            controls
        }
        .padding(.top, 8)
        .padding(.bottom, 12)
        .sheet(isPresented: $showLyricsEditor) {
            LyricsEditorView(track: track)
                .presentationDetents([.large])
                .presentationBackground(.ultraThinMaterial)
                .presentationCornerRadius(36)
        }
        .onChange(of: videoEnabled) { _, enabled in
            if !enabled && mode == .video { mode = .artwork }
        }
        .onChange(of: mode) { _, newMode in
            if newMode != .video { videoExpanded = false }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Picker("View", selection: $mode) {
                Label("Cover", systemImage: "square.stack").tag(Mode.artwork)
                Label("Lyrics", systemImage: "text.bubble").tag(Mode.lyrics)
                if videoEnabled { Label("Video", systemImage: "play.rectangle").tag(Mode.video) }
            }
            .pickerStyle(.segmented)

            Button {
                showQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .glassEffect(in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Up Next")

            Button {
                showSleepTimer = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "timer")
                        .font(.system(size: 15, weight: .semibold))
                    if let remaining = sleepTimer.remaining {
                        Text(sleepTimer.title)
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(sleepTimer.remaining == nil ? .white : Color.accentColor)
                .frame(minWidth: 36, minHeight: 36)
                .padding(.horizontal, sleepTimer.remaining == nil ? 0 : 9)
                .glassEffect(in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(sleepTimer.remaining == nil ? "Sleep timer" : "Sleep timer, \(sleepTimer.title) remaining")
            .sheet(isPresented: $showSleepTimer) {
                sleepTimerSheet
                    .presentationDetents([.height(320)])
                    .presentationBackground(.ultraThinMaterial)
                    .presentationCornerRadius(36)
            }
        }
        .padding(.horizontal, 20)
    }

    private var sleepTimerSheet: some View {
        VStack(spacing: 18) {
            Text("Sleep Timer")
                .font(.title3.weight(.bold))
            Text("Music fades out over 5 seconds, then pauses.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)

            VStack(spacing: 8) {
                ForEach(SleepTimer.options, id: \.self) { seconds in
                    Button {
                        sleepTimer.set(seconds, onExpiry: { player.pause() }) { volume in
                            player.setFadeVolume(volume)
                        }
                        showSleepTimer = false
                    } label: {
                        HStack {
                            Text(seconds == 0 ? "Off" : "\(sleepTimer.label(seconds))")
                                .font(.body.weight(.medium))
                            Spacer()
                            if sleepTimer.remaining == nil && seconds == 0
                                || sleepTimer.remaining.map({ abs($0 - seconds) < 1 }) == true {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(.white.opacity(0.07), in: .rect(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(24)
    }

    private func artworkSection(for track: Track) -> some View {
        VStack(spacing: 22) {
            artworkImage(for: track)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 360, maxHeight: 360)
                .clipShape(.rect(cornerRadius: 30))
                .shadow(color: .black.opacity(0.55), radius: 28, y: 16)
            VStack(spacing: 5) {
                Text(track.title)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(track.artist)
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            .padding(.horizontal, 32)
        }
        .padding(.horizontal, 30)
        .transition(.blurReplace)
    }

    private func lyricsSection(for track: Track) -> some View {
        Group {
            if isLoadingLyrics {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Finding lyrics…")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.5))
                }
            } else if lyrics.lines.isEmpty {
                noLyricsState(for: track)
            } else if lyrics.isSynced {
                LetterLyricsView(lyrics: lyrics)
            } else {
                plainLyricsList
            }
        }
        .overlay(alignment: .topTrailing) {
            if !isLoadingLyrics, !lyrics.lines.isEmpty {
                Button {
                    showLyricsEditor = true
                } label: {
                    Image(systemName: "text.badge.plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .glassEffect(in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit lyrics")
                .padding(.trailing, 16)
                .padding(.top, 4)
            }
        }
        .transition(.blurReplace)
    }

    private func noLyricsState(for track: Track) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "quote.opening").font(.system(size: 32, weight: .medium))
            Text("No lyrics found").font(.headline)
            Text("Checked the free LRCLIB database for “\(track.title)”.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
            Button {
                showLyricsEditor = true
            } label: {
                Label("Add lyrics yourself", systemImage: "text.badge.plus")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .foregroundStyle(.white.opacity(0.75))
        .padding(.horizontal, 30)
    }

    /// What sits behind the floating video: the lyrics, animating as usual.
    private func videoBackdrop(for track: Track) -> some View {
        Group {
            if lyrics.isSynced, !lyrics.lines.isEmpty {
                LetterLyricsView(lyrics: lyrics)
            } else if !lyrics.lines.isEmpty {
                plainLyricsList
            } else if isLoadingLyrics {
                ProgressView().tint(.white)
            } else {
                artworkSection(for: track)
            }
        }
        .transition(.blurReplace)
    }

    /// The video rides on top of the lyrics as a draggable glass window.
    @ViewBuilder
    private var floatingVideoLayer: some View {
        if videoEnabled, mode == .video, let track = player.currentTrack {
            GeometryReader { geo in
                FloatingVideoWindow(
                    track: track,
                    containerSize: geo.size,
                    position: $videoPosition,
                    isExpanded: $videoExpanded,
                    onClose: {
                        withAnimation(.snappy(duration: 0.3)) {
                            videoExpanded = false
                            mode = .lyrics
                        }
                    }
                )
            }
            .transition(.opacity)
        }
    }

    private var plainLyricsList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(lyrics.lines) { line in
                    Text(line.text)
                        .font(.system(size: lyricsFontSize * 0.73, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.78))
                }
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 30)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Playback controls

    private var scrubber: some View {
        VStack(spacing: 6) {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { _ in
                Slider(
                    value: Binding(
                        get: { scrubPosition ?? player.currentTime },
                        set: { scrubPosition = $0 }
                    ),
                    in: 0...max(player.duration, 0.1)
                ) { editing in
                    if !editing {
                        if let position = scrubPosition { player.seek(to: position) }
                        scrubPosition = nil
                    }
                }
                .tint(.white)
            }
            HStack {
                Text(Self.timeString(player.currentTime))
                Spacer()
                Text(Self.timeString(player.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
        .padding(.horizontal, 28)
    }

    private var controls: some View {
        HStack(spacing: 18) {
            Button {
                toggleTap += 1
                withAnimation(.snappy) { player.toggleShuffle() }
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(player.isShuffled ? Color.accentColor : Color.white.opacity(0.5))
            }
            .accessibilityLabel(player.isShuffled ? "Shuffle on" : "Shuffle off")

            Button {
                controlTap += 1
                withAnimation(.snappy) { player.previous() }
            } label: {
                Image(systemName: "backward.fill").font(.title2)
            }

            Button {
                controlTap += 1
                withAnimation(.snappy) { player.togglePlayPause() }
            } label: {
                ZStack {
                    Circle().fill(.white)
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.black)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 72, height: 72)
            }
            .buttonStyle(.plain)
            .animation(.snappy(duration: 0.25), value: player.isPlaying)

            Button {
                controlTap += 1
                withAnimation(.snappy) { player.next() }
            } label: {
                Image(systemName: "forward.fill").font(.title2)
            }

            Button {
                toggleTap += 1
                withAnimation(.snappy) { player.cycleRepeat() }
            } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(player.repeatMode == .off ? Color.white.opacity(0.5) : Color.accentColor)
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(
                player.repeatMode == .one ? "Repeat one"
                    : player.repeatMode == .all ? "Repeat all" : "Repeat off"
            )
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .sensoryFeedback(.impact(weight: .light), trigger: controlTap)
        .sensoryFeedback(.selection, trigger: toggleTap)
        .padding(.bottom, 10)
    }

    // MARK: - Supporting views

    private var background: some View {
        ZStack {
            Color(red: 0.05, green: 0.045, blue: 0.085)
            if let track = player.currentTrack,
               let data = track.artworkData,
               let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                    .blur(radius: 70)
                    .overlay(Color.black.opacity(0.5))
                    .scaleEffect(1.3)
            }
        }
        .ignoresSafeArea()
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "waveform")
                .font(.system(size: 46, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 120, height: 120)
                .background(.white.opacity(0.06), in: .circle)
                .glassEffect()
            VStack(spacing: 8) {
                Text("Nothing playing")
                    .font(.title3.weight(.semibold))
                Text("Add songs in Library, then play them here with letter-by-letter lyrics and beat-synced haptics.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(40)
    }

    @ViewBuilder
    private func artworkImage(for track: Track) -> some View {
        if let data = track.artworkData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 30).fill(.white.opacity(0.08))
                Image(systemName: "waveform")
                    .font(.system(size: 54))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
    }

    // MARK: - Helpers

    private func loadLyrics(for track: Track, quietly: Bool = false) async {
        if !quietly { isLoadingLyrics = true }
        let base: Lyrics
        if let pasted = customLyrics.text(for: track) {
            base = LyricsParser.parse(
                lrc: pasted,
                trackDuration: track.duration,
                attribution: "Your lyrics"
            )
        } else {
            base = await LRCLIBClient.shared.lyrics(for: track)
        }
        lyrics = base.shifted(by: customLyrics.offset(for: track))
        isLoadingLyrics = false
    }

    static func timeString(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0 else { return "0:00" }
        let total = Int(time.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Small animated equalizer bars shown next to the playing track.
struct PlayingBars: View {
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .frame(width: 3, height: 5 + max(2, 10 * abs(sin(t * 4 + Double(index) * 1.1))))
                }
            }
            .frame(height: 16, alignment: .bottom)
        }
        .foregroundStyle(.tint)
    }
}
