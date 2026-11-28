//
//  MediaPicker.swift
//  Lyra
//

import MediaPlayer
import SwiftUI

/// Sheet wrapper around the system media library picker.
struct MediaPicker: UIViewControllerRepresentable {
    var onPick: ([MPMediaItem]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> MPMediaPickerController {
        let picker = MPMediaPickerController(mediaTypes: .music)
        picker.allowsPickingMultipleItems = true
        picker.prompt = "Choose songs to add to Lyra"
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: MPMediaPickerController, context: Context) {}

    final class Coordinator: NSObject, MPMediaPickerControllerDelegate {
        let onPick: ([MPMediaItem]) -> Void

        init(onPick: @escaping ([MPMediaItem]) -> Void) {
            self.onPick = onPick
        }

        func mediaPicker(_ mediaPicker: MPMediaPickerController, didPick mediaItems: [MPMediaItem]) {
            onPick(mediaItems)
            mediaPicker.dismiss(animated: true)
        }

        func mediaPickerDidCancel(_ mediaPicker: MPMediaPickerController) {
            mediaPicker.dismiss(animated: true)
        }
    }
}
