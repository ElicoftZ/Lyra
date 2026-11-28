//
//  LyraApp.swift
//  Lyra
//

import SwiftUI

@main
struct LyraApp: App {
    @State private var library = LibraryStore()
    @State private var player = PlayerEngine()
    @State private var haptics = MusicHaptics()
    @State private var customLyrics = CustomLyricsStore()
    @State private var playlistStore = PlaylistStore()
    @State private var sleepTimer = SleepTimer()
    @State private var songIdentifier = SongIdentifier()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(library)
                .environment(player)
                .environment(haptics)
                .environment(customLyrics)
                .environment(playlistStore)
                .environment(sleepTimer)
                .environment(songIdentifier)
                .tint(Color(red: 1.0, green: 0.71, blue: 0.34))
                .preferredColorScheme(.dark)
                .task {
                    library.load()
                    customLyrics.load()
                    playlistStore.load()
                    songIdentifier.bind(to: player)
                }
        }
    }
}
