//
//  PlaylistsView.swift
//  Lyra
//

import SwiftUI
import UIKit

/// Named playlists: tap one to open it, tap its play button to hear it right away.
struct PlaylistsView: View {
    @Environment(PlaylistStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerEngine.self) private var player

    @State private var showNewPlaylist = false
    @State private var newName = ""
    @State private var selected: Playlist?
    @State private var tap = 0

    var body: some View {
        NavigationStack {
            Group {
                if store.playlists.isEmpty {
                    emptyState
                } else {
                    playlistList
                }
            }
            .navigationTitle("Playlists")
            .navigationDestination(item: $selected) { playlist in
                PlaylistDetailView(playlistID: playlist.id)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        newName = ""
                        showNewPlaylist = true
                    } label: {
                        Label("New playlist", systemImage: "plus.circle.fill")
                    }
                }
            }
            .alert("New playlist", isPresented: $showNewPlaylist) {
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) { newName = "" }
                Button("Create") {
                    store.create(named: newName)
                    newName = ""
                }
            } message: {
                Text("Give your playlist a name. You can fill it from the Library.")
            }
        }
    }

    // MARK: - List

    private var playlistList: some View {
        List {
            ForEach(store.playlists) { playlist in
                row(playlist)
            }
            .onDelete { store.delete(at: $0) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func row(_ playlist: Playlist) -> some View {
        let tracks = store.tracks(of: playlist.id, in: library)
        return HStack(spacing: 10) {
            Button {
                selected = playlist
            } label: {
                HStack(spacing: 12) {
                    cover(for: playlist)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(playlist.name)
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                        Text(Self.countLabel(tracks.count))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Button {
                tap += 1
                playPlaylist(playlist)
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(tracks.isEmpty ? Color.secondary : Color.accentColor)
            }
            .buttonStyle(.plain)
            .disabled(tracks.isEmpty)
            .accessibilityLabel("Play \(playlist.name)")
        }
        .sensoryFeedback(.impact(weight: .light), trigger: tap)
    }

    @ViewBuilder
    private func cover(for playlist: Playlist) -> some View {
        if let data = store.tracks(of: playlist.id, in: library).first?.artworkData,
           let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 46, height: 46)
                .clipShape(.rect(cornerRadius: 9))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.08))
                Image(systemName: "rectangle.stack.fill")
                    .foregroundStyle(.white.opacity(0.4))
            }
            .frame(width: 46, height: 46)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            Image(systemName: "rectangle.stack.badge.plus")
                .font(.system(size: 44))
                .foregroundStyle(.white.opacity(0.7))
            Text("No playlists yet")
                .font(.title3.weight(.semibold))
            Text("Make a playlist, then add songs to it from your Library.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                newName = ""
                showNewPlaylist = true
            } label: {
                Label("New playlist", systemImage: "plus")
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Playback

    private func playPlaylist(_ playlist: Playlist) {
        let tracks = store.tracks(of: playlist.id, in: library)
        guard let first = tracks.first else { return }
        player.play(first, in: tracks, index: 0)
    }

    static func countLabel(_ count: Int) -> String {
        switch count {
        case 0: return "Empty"
        case 1: return "1 song"
        default: return "\(count) songs"
        }
    }
}
