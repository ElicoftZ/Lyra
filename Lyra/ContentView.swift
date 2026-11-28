//
//  ContentView.swift
//  Lyra
//

import SwiftUI

struct ContentView: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(MusicHaptics.self) private var haptics
    @Environment(SleepTimer.self) private var sleepTimer
    @Environment(SongIdentifier.self) private var songIdentifier

    var body: some View {
        TabView {
            Tab("Now Playing", systemImage: "waveform") {
                NowPlayingView()
            }
            Tab("Library", systemImage: "music.note.list") {
                LibraryView()
            }
            Tab("Playlists", systemImage: "rectangle.stack") {
                PlaylistsView()
            }
            Tab("Settings", systemImage: "gearshape") {
                SettingsView()
            }
        }
        .alert("Playback", isPresented: Binding(
            get: { player.lastError != nil },
            set: { if !$0 { player.clearError() } }
        )) {
            Button("OK") { player.clearError() }
        } message: {
            Text(player.lastError ?? "")
        }
        .onChange(of: player.currentTrack?.id) { _, _ in
            guard let track = player.currentTrack else { return }
            Task {
                await songIdentifier.identify(track)
                haptics.checkTrack(isrc: songIdentifier.isrc(for: track))
            }
        }
        .onChange(of: player.isPlaying) { _, isPlaying in
            if isPlaying {
                haptics.startPolling { player.currentLevel }
            } else {
                haptics.stopPolling()
                // A pause from the user (or another part of the app) cancels an
                // active timer; the timer's own fade calls pause separately.
                if sleepTimer.remaining != nil, !sleepTimer.didFinish {
                    sleepTimer.cancel()
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
