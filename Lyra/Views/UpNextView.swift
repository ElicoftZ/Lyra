//
//  UpNextView.swift
//  Lyra
//

import SwiftUI
import UIKit

/// The play queue from the current position onward: jump, reorder and remove.
struct UpNextView: View {
    @Environment(PlayerEngine.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var tap = 0

    var body: some View {
        NavigationStack {
            List {
                if let current = player.currentTrack {
                    Section {
                        currentRow(current)
                            .listRowBackground(Color.white.opacity(0.05))
                            .listRowSeparator(.hidden)
                    } header: {
                        header("Now Playing")
                    }
                }

                Section {
                    if player.upNext.isEmpty {
                        emptyRow
                    } else {
                        ForEach(player.upNext) { track in
                            Button {
                                tap += 1
                                player.jump(to: track)
                            } label: {
                                row(track)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.white.opacity(0.05))
                            .listRowSeparator(.hidden)
                        }
                        .onMove { player.moveUpNext(from: $0, to: $1) }
                        .onDelete { player.removeUpNext(at: $0) }
                    }
                } header: {
                    header("Next Up")
                } footer: {
                    if !player.upNext.isEmpty {
                        Text("Tap to jump ahead · Swipe left to remove · Edit to reorder")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.35))
                    }
                }
            }
            .listStyle(.plain)
            .listRowSpacing(4)
            .scrollContentBackground(.hidden)
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: tap)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    EditButton()
                        .disabled(player.upNext.isEmpty)
                }
            }
        }
    }

    // MARK: - Rows

    private func currentRow(_ track: Track) -> some View {
        HStack(spacing: 12) {
            thumb(for: track)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(.tint)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            PlayingBars(isPlaying: player.isPlaying)
        }
        .padding(.vertical, 2)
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
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(NowPlayingView.timeString(track.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.45))
        }
        .contentShape(.rect)
        .padding(.vertical, 2)
    }

    private var emptyRow: some View {
        VStack(spacing: 6) {
            Text("Nothing up next")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
            Text("Start a song from the library and the rest of its queue lines up here.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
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

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.45))
    }
}

#Preview {
    UpNextView()
        .environment(PlayerEngine())
        .preferredColorScheme(.dark)
}
