//
//  MediaPicker.swift
//  Lyra
//

import MediaPlayer
import SwiftUI

/// Sheet wrapper around the system media library picker.
///
/// The picker never dismisses itself: it reports the choice and the caller
/// clears the presentation binding, which is what SwiftUI needs to close the
/// sheet. Dismissing the controller directly left the binding stuck at `true`,
/// so the picker could only ever be opened once.
struct MediaPicker: UIViewControllerRepresentable {
    var onPick: ([MPMediaItem]) -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> MPMediaPickerController {
        let picker = MPMediaPickerController(mediaTypes: .music)
        // Single selection completes as soon as the user taps a song.
        picker.allowsPickingMultipleItems = false
        // MediaPlayer plays library items by persistent ID, including protected
        // and cloud items that cannot be opened as AVAudioFile instances.
        picker.showsCloudItems = true
        picker.showsItemsWithProtectedAssets = true
        picker.prompt = "Choose songs to add to Lyra"
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: MPMediaPickerController, context: Context) {}

    final class Coordinator: NSObject, MPMediaPickerControllerDelegate {
        let onPick: ([MPMediaItem]) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping ([MPMediaItem]) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func mediaPicker(_ mediaPicker: MPMediaPickerController, didPick mediaItems: [MPMediaItem]) {
            onPick(mediaItems)
        }

        func mediaPickerDidCancel(_ mediaPicker: MPMediaPickerController) {
            onCancel()
        }
    }
}
