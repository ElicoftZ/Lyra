//
//  PlaylistDetailView.swift
//  Lyra
//

import SwiftUI
import UIKit

/// One playlist: play it, tap a song to start there, reorder or remove songs.
struct PlaylistDetailView: View {
    let playlistID: UUID

    @Environment(PlaylistStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerEngine.self) private var player

    @State private var tap = 0

    private var playlist: Playlist? {
        store.playlists.first { $0.id == playlistID }
    }

    private var tracks: [Track] {
        store.tracks(of: playlistID, in: library)
    }

    var body: some View {
        Group {
            if let playlist {
                List {
                    Section {
                        playAllRow
                    }

                    Section {
                        if tracks.isEmpty {
                            emptyRow
                        } else {
                            ForEach(tracks) { track in
                                Button {
                                    tap += 1
                                    play(from: track)
                                } label: {
                                    row(track)
                                }
                                .buttonStyle(.plain)
                            }
                            .onMove { store.moveTracks(from: $0, to: $1, in: playlistID) }
                            .onDelete { store.removeTracks(at: $0, from: playlistID) }
                        }
                    } header: {
                        if !tracks.isEmpty { Text("Songs") }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .navigationTitle(playlist.name)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        EditButton()
                            .disabled(tracks.isEmpty)
                    }
                }
            } else {
                ContentUnavailableView("Playlist removed", systemImage: "rectangle.stack")
            }
        }
        .task { store.prune(playlistID, keeping: Set(library.tracks.map(\.id))) }
        .sensoryFeedback(.impact(weight: .light), trigger: tap)
    }

    // MARK: - Rows

    private var playAllRow: some View {
        Button {
            guard let first = tracks.first else { return }
            tap += 1
            player.play(first, in: tracks, index: 0)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 34, height: 34)
                    .background(Color.accentColor, in: .circle)
                Text("Play")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                Spacer(minLength: 0)
                Text(PlaylistsView.countLabel(tracks.count))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(tracks.isEmpty)
    }

    private func row(_ track: Track) -> some View {
        HStack(spacing: 12) {
            thumb(for: track)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if track.id == player.currentTrack?.id {
                PlayingBars(isPlaying: player.isPlaying)
            } else {
                Text(NowPlayingView.timeString(track.duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
        .padding(.vertical, 2)
    }

    private var emptyRow: some View {
        VStack(spacing: 6) {
            Text("No songs yet")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
            Text("Long-press a song in the Library and add it to this playlist.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    @ViewBuilder
    private func thumb(for track: Track) -> some View {
        if let data = track.artworkData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 9))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.08))
                Image(systemName: "music.note")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.45))
            }
            .frame(width: 44, height: 44)
        }
    }

    // MARK: - Playback

    private func play(from track: Track) {
        guard let index = tracks.firstIndex(where: { $0.id == track.id }) else { return }
        player.play(track, in: tracks, index: index)
    }
}
