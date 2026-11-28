//
//  Track.swift
//  Lyra
//

import Foundation

struct Track: Identifiable, Codable, Hashable {
    enum Source: String, Codable {
        case imported
        case mediaLibrary
    }

    var id = UUID()
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval
    var source: Source
    var storedFileName: String?
    var mediaLibraryURL: String?
    var artworkData: Data?
    /// Stable across launches; the Music library is played by MediaPlayer, not AVAudioFile.
    var mediaLibraryID: UInt64?

    var audioURL: URL? {
        if let storedFileName {
            return Self.musicDirectory.appendingPathComponent(storedFileName)
        }
        if let mediaLibraryURL {
            return URL(string: mediaLibraryURL)
        }
        return nil
    }

    static var musicDirectory: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Music", isDirectory: true)
    }
}
