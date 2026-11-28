//
//  LibraryView.swift
//  Lyra
//

import SwiftUI
import UniformTypeIdentifiers
import UIKit
import MediaPlayer

struct LibraryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerEngine.self) private var player
    @Environment(PlaylistStore.self) private var playlists

    @State private var showFileImporter = false
    @State private var showMediaPicker = false
    @State private var importNotice: String?
    @State private var controlTap = 0
    @State private var showNewPlaylist = false
    @State private var newPlaylistName = ""
    @State private var pendingTrack: Track?

    var body: some View {
        NavigationStack {
            Group {
                if library.tracks.isEmpty {
                    emptyState
                } else {
                    List {
                        ForEach(library.tracks) { track in
                            row(for: track)
                        }
                        .onDelete { library.remove(at: $0) }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .alert("New playlist", isPresented: $showNewPlaylist) {
                        TextField("Name", text: $newPlaylistName)
                        Button("Cancel", role: .cancel) { pendingTrack = nil }
                        Button("Create") {
                            let playlist = playlists.create(named: newPlaylistName)
                            if let track = pendingTrack {
                                playlists.add(track, to: playlist.id)
                            }
                            pendingTrack = nil
                            newPlaylistName = ""
                        }
                    } message: {
                        if let pendingTrack {
                            Text("“\(pendingTrack.title)” will be added to it.")
                        } else {
                            Text("Give your playlist a name.")
                        }
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Import audio files", systemImage: "folder") {
                            openFileImporter()
                        }
                        Button("From Apple Music library", systemImage: "music.note") {
                            openMediaLibrary()
                        }
                    } label: {
                        Label("Add music", systemImage: "plus.circle.fill")
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .aiff],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    Task {
                        let report = await library.importFiles(at: urls)
                        importNotice = report.message ?? "No audio files were selected."
                    }
                case .failure(let error):
                    importNotice = error.localizedDescription
                }
            }
            .sheet(isPresented: $showMediaPicker) {
                MediaPicker(
                    onPick: { items in
                        showMediaPicker = false
                        let report = library.add(mediaItems: items)
                        if let message = report.message {
                            importNotice = message
                        }
                    },
                    onCancel: { showMediaPicker = false }
                )
            }
            .overlay {
                if library.isImporting {
                    ProgressView("Importing…")
                        .tint(.white)
                        .padding(24)
                        .background(.ultraThinMaterial, in: .rect(cornerRadius: 20))
                }
            }
            .alert(
                "Import",
                isPresented: Binding(
                    get: { importNotice != nil },
                    set: { if !$0 { importNotice = nil } }
                )
            ) {
                Button("OK", role: .cancel) { importNotice = nil }
            } message: {
                Text(importNotice ?? "")
            }
        }
    }

    // MARK: - Import entry points

    /// A presentation started while a menu is still dismissing can be dropped,
    /// so the picker opens on the next runloop turn instead of immediately.
    private func openFileImporter() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            showFileImporter = true
        }
    }

    private func openMediaLibrary() {
        switch MPMediaLibrary.authorizationStatus() {
        case .authorized:
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                showMediaPicker = true
            }
        case .notDetermined:
            MPMediaLibrary.requestAuthorization { status in
                Task { @MainActor in
                    if status == .authorized {
                        try? await Task.sleep(for: .milliseconds(150))
                        showMediaPicker = true
                    } else {
                        importNotice = Self.mediaAccessMessage
                    }
                }
            }
        case .denied, .restricted:
            importNotice = Self.mediaAccessMessage
        @unknown default:
            showMediaPicker = true
        }
    }

    private static let mediaAccessMessage =
        "Lyra can't read your music library. Open Settings → Privacy & Security → "
        + "Media & Apple Music and turn on Lyra, then try again."

    // MARK: - Rows

    private func row(for track: Track) -> some View {
        Button {
            controlTap += 1
            guard let index = library.tracks.firstIndex(of: track) else { return }
            player.play(track, in: library.tracks, index: index)
        } label: {
            HStack(spacing: 14) {
                thumb(for: track)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .fontWeight(.medium)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if track.id == player.currentTrack?.id {
                    PlayingBars(isPlaying: player.isPlaying)
                } else {
                    Text(NowPlayingView.timeString(track.duration))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: controlTap)
        .contextMenu {
            Menu("Add to playlist") {
                ForEach(playlists.playlists) { playlist in
                    Button(playlist.name) {
                        playlists.add(track, to: playlist.id)
                    }
                }
                if !playlists.playlists.isEmpty { Divider() }
                Button("New playlist…") {
                    pendingTrack = track
                    newPlaylistName = ""
                    showNewPlaylist = true
                }
            }
        }
    }

    @ViewBuilder
    private func thumb(for track: Track) -> some View {
        if let data = track.artworkData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 54, height: 54)
                .clipShape(.rect(cornerRadius: 10))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.08))
                Image(systemName: "music.note")
                    .foregroundStyle(.secondary)
            }
            .frame(width: 54, height: 54)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "music.note.house.fill")
                .font(.system(size: 44))
                .foregroundStyle(.white.opacity(0.7))
            Text("Your library is empty")
                .font(.title3.weight(.semibold))
            Text("Import audio files, or pick songs from your device's music library.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                openFileImporter()
            } label: {
                Label("Import audio files", systemImage: "folder.badge.plus")
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            Button {
                openMediaLibrary()
            } label: {
                Label("From Apple Music library", systemImage: "music.note.list")
            }
            .buttonStyle(.bordered)
        }
        .padding(30)
    }
}
