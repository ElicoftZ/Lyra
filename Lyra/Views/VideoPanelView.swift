//
//  VideoPanelView.swift
//  Lyra
//

import SwiftUI
import WebKit

/// Plays the track's official video from YouTube's free embed player.
struct VideoPanelView: View {
    let track: Track

    private enum LoadState {
        case searching
        case playing(id: String)
        case unavailable
    }

    @State private var state: LoadState = .searching

    var body: some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.92))
            switch state {
            case .searching:
                ProgressView().tint(.white)
            case .playing(let id):
                if let url = URL(string: "https://www.youtube.com/embed/\(id)?playsinline=1&autoplay=1&rel=0&modestbranding=1") {
                    WebView(url: url)
                }
            case .unavailable:
                VStack(spacing: 8) {
                    Image(systemName: "play.slash").font(.title2)
                    Text("No video found").font(.footnote.weight(.medium))
                }
                .foregroundStyle(.white.opacity(0.6))
            }
        }
        .task(id: track.id) {
            state = .searching
            if let id = await YouTubeFinder.findVideoID(for: track) {
                state = .playing(id: id)
            } else {
                state = .unavailable
            }
        }
    }
}
