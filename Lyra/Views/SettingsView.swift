//
//  SettingsView.swift
//  Lyra
//

import SwiftUI

struct SettingsView: View {
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("videoEnabled") private var videoEnabled = true
    @AppStorage("autoplayNext") private var autoplayNext = true
    @AppStorage("lyricsFontSize") private var lyricsFontSize = 30.0
    @AppStorage("lyricsGlowIntensity") private var lyricsGlowIntensity = 0.55
    @AppStorage("lyricsHighlightColor") private var lyricsHighlightColor: LyricsHighlightColor = .amber

    var body: some View {
        NavigationStack {
            Form {
                Section("Playback") {
                    Toggle("Autoplay next track", isOn: $autoplayNext)
                    Toggle("Music haptics", isOn: $hapticsEnabled)
                }
                Section("Lyrics appearance") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Font size")
                            Spacer()
                            Text("\(Int(lyricsFontSize)) pt")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $lyricsFontSize, in: 18...40, step: 1)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Glow intensity")
                            Spacer()
                            Text("\(Int(lyricsGlowIntensity * 100))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $lyricsGlowIntensity, in: 0...1, step: 0.05)
                    }
                    Picker("Highlight color", selection: $lyricsHighlightColor) {
                        ForEach(LyricsHighlightColor.allCases) { color in
                            Text(color.label).tag(color)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Extras") {
                    Toggle("Show music videos", isOn: $videoEnabled)
                }
                Section("About") {
                    LabeledContent("Lyrics", value: "LRCLIB.net — free, open lyrics")
                    LabeledContent("Videos", value: "YouTube embeds")
                    LabeledContent("Haptics", value: "iOS 18 Music Haptics")
                    LabeledContent("Version", value: "\(appVersion) (\(buildNumber))")
                }
            }
            .navigationTitle("Settings")
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    private var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }
}
