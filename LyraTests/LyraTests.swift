//
//  LyraTests.swift
//  LyraTests
//

import AVFoundation
import Foundation
import Testing
@testable import Lyra

struct LyraTests {
    @Test @MainActor func importsAudioFromNestedFolderAndReportsBrokenFiles() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let nested = folder.appendingPathComponent("Album")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_410))
        buffer.frameLength = 4_410
        let file = try AVAudioFile(forWriting: nested.appendingPathComponent("Song.wav"), settings: format.settings)
        try file.write(from: buffer)
        try Data("not music".utf8).write(to: nested.appendingPathComponent("Broken.mp3"))
        try Data("ignored".utf8).write(to: nested.appendingPathComponent("Notes.txt"))

        let library = LibraryStore()
        let report = await library.importFiles(at: [folder])
        #expect(report.added == 1)
        #expect(report.failed.count == 1)
        #expect(library.tracks.last?.title == "Song")
        #expect(library.tracks.last?.audioURL.map { FileManager.default.fileExists(atPath: $0.path) } == true)
    }
}
