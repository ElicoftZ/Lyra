//
//  LibraryView.swift
//  Lyra
//

import SwiftUI
import UIKit
import MediaPlayer

struct LibraryView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlayerEngine.self) private var player
    @Environment(PlaylistStore.self) private var playlists

    @State private var documentPickerKind: DocumentPicker.Kind?
    @State private var showImportOptions = false
    @State private var showMediaPicker = false
    @State private var importNotice: String?
    @State private var pendingImportNotice: String?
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
                    Button("Add music", systemImage: "plus.circle.fill") {
                        showImportOptions = true
                    }
                }
            }
            .confirmationDialog("Add music", isPresented: $showImportOptions) {
                Button("Choose an audio file") { presentImporter(folder: false) }
                Button("Import a folder") { presentImporter(folder: true) }
                Button("Choose from Music library") { openMediaLibrary() }
            }
            .sheet(item: $documentPickerKind, onDismiss: {
                if let pendingImportNotice {
                    importNotice = pendingImportNotice
                    self.pendingImportNotice = nil
                }
            }) { kind in
                DocumentPicker(kind: kind, onPick: { urls in
                    Task {
                        let report = await library.importFiles(at: urls)
                        pendingImportNotice = report.message ?? "No playable audio files found."
                        documentPickerKind = nil
                    }
                }, onCancel: {
                    documentPickerKind = nil
                })
                .overlay {
                    if library.isImporting {
                        ZStack {
                            Color.black.opacity(0.45)
                            ProgressView("Importing…")
                                .padding(24)
                                .background(.ultraThinMaterial, in: .rect(cornerRadius: 20))
                        }
                        .ignoresSafeArea()
                    }
                }
            }
            .sheet(isPresented: $showMediaPicker, onDismiss: {
                if let pendingImportNotice {
                    importNotice = pendingImportNotice
                    self.pendingImportNotice = nil
                }
            }) {
                MediaPicker(
                    onPick: { items in
                        let report = library.add(mediaItems: items)
                        pendingImportNotice = report.message ?? "No songs were selected."
                        showMediaPicker = false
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

    private func openFileImporter() {
        documentPickerKind = .file
    }

    private func presentImporter(folder: Bool) {
        // Don't present a document picker before the action sheet is gone.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            documentPickerKind = folder ? .folder : .file
        }
    }

    private func openMediaLibrary() {
        Task {
            let status = MPMediaLibrary.authorizationStatus() == .notDetermined
                ? await MPMediaLibrary.requestAuthorization()
                : MPMediaLibrary.authorizationStatus()
            if status == .authorized {
                try? await Task.sleep(for: .milliseconds(400))
                showMediaPicker = true
            } else {
                importNotice = Self.mediaAccessMessage
            }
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
                Label("Choose an audio file", systemImage: "folder.badge.plus")
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            Button {
                documentPickerKind = .folder
            } label: {
                Label("Import a folder", systemImage: "folder")
            }
            .buttonStyle(.bordered)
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
