//
//  LyricsEditorView.swift
//  Lyra
//

import SwiftUI

/// Paste .lrc or plain lyrics for a track, and nudge their timing.
struct LyricsEditorView: View {
    let track: Track

    @Environment(CustomLyricsStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var offset: Double = 0
    @State private var didPrepare = false

    private var offsetLabel: String {
        String(format: "%+.1f s", offset)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .font(.system(size: 15, design: .monospaced))
                        .frame(minHeight: 220)
                        .scrollContentBackground(.hidden)
                        .overlay(alignment: .topLeading) {
                            if text.isEmpty {
                                Text("Paste .lrc with [00:12.30] timestamps, or plain lyrics.")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.white.opacity(0.3))
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                } header: {
                    Text("Lyrics")
                } footer: {
                    Text("Timed lines light up letter by letter. Plain text scrolls as static lines.")
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Timing offset")
                            Spacer()
                            Text(offsetLabel)
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.6))
                        }
                        Slider(value: $offset, in: -5...5, step: 0.1)
                    }
                } footer: {
                    Text("Shifts the letter-by-letter animation earlier or later, by up to five seconds.")
                }

                if store.hasCustomText(for: track) {
                    Section {
                        Button("Remove my lyrics", role: .destructive) {
                            store.removeCustomText(for: track)
                            dismiss()
                        }
                    } footer: {
                        Text("Goes back to the lyrics found for this track.")
                    }
                }
            }
            .navigationTitle(track.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.save(text: text, offset: offset, for: track)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                guard !didPrepare else { return }
                didPrepare = true
                text = store.text(for: track) ?? ""
                offset = store.offset(for: track)
            }
        }
    }
}
