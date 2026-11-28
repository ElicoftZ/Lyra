//
//  FloatingVideoWindow.swift
//  Lyra
//

import SwiftUI

/// The track's video as a small draggable glass window that floats over the
/// lyrics, with buttons to grow it to the whole player and to close it.
struct FloatingVideoWindow: View {
    let track: Track
    let containerSize: CGSize
    @Binding var position: CGPoint?
    @Binding var isExpanded: Bool
    var onClose: () -> Void

    @State private var dragTranslation: CGSize = .zero
    @State private var isDragging = false

    private let inset: CGFloat = 12

    // MARK: - Geometry

    private var floatingSize: CGSize {
        let width = min(max(containerSize.width * 0.55, 150), 250)
        return CGSize(width: width, height: width * 9 / 16)
    }

    private var windowSize: CGSize {
        isExpanded ? containerSize : floatingSize
    }

    private var cornerRadius: CGFloat {
        isExpanded ? 0 : 22
    }

    private var defaultCenter: CGPoint {
        CGPoint(
            x: containerSize.width - floatingSize.width / 2 - 16,
            y: containerSize.height - floatingSize.height / 2 - 210
        )
    }

    private var restingCenter: CGPoint {
        if isExpanded {
            return CGPoint(x: containerSize.width / 2, y: containerSize.height / 2)
        }
        return clamp(position ?? defaultCenter)
    }

    private var dragCenter: CGPoint {
        CGPoint(
            x: restingCenter.x + dragTranslation.width,
            y: restingCenter.y + dragTranslation.height
        )
    }

    /// Keeps the small window fully on screen, whatever the user drags it to.
    private func clamp(_ point: CGPoint) -> CGPoint {
        let size = floatingSize
        let lowerX = size.width / 2 + inset
        let upperX = containerSize.width - size.width / 2 - inset
        let lowerY = size.height / 2 + inset
        let upperY = containerSize.height - size.height / 2 - inset
        return CGPoint(
            x: max(lowerX, min(point.x, max(upperX, lowerX))),
            y: max(lowerY, min(point.y, max(upperY, lowerY)))
        )
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            VideoPanelView(track: track)
                .clipShape(.rect(cornerRadius: isExpanded ? 0 : 18))
                .padding(isExpanded ? 0 : 6)

            controlsOverlay
        }
        .frame(width: windowSize.width, height: windowSize.height)
        .glassEffect(in: .rect(cornerRadius: cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
        .shadow(color: .black.opacity(isDragging ? 0.6 : 0.45), radius: isDragging ? 34 : 22, y: isDragging ? 16 : 9)
        .scaleEffect(isDragging ? 1.03 : 1)
        .position(x: dragCenter.x, y: dragCenter.y)
        .gesture(dragGesture)
        .animation(.snappy(duration: 0.32), value: isExpanded)
        .animation(.snappy(duration: 0.2), value: isDragging)
    }

    // MARK: - Controls

    private var controlsOverlay: some View {
        VStack {
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                glassButton(
                    systemImage: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    label: isExpanded ? "Collapse video" : "Expand video"
                ) {
                    withAnimation(.snappy(duration: 0.34)) { isExpanded.toggle() }
                }
                glassButton(systemImage: "xmark", label: "Close video", action: onClose)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
    }

    private func glassButton(
        systemImage: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(.black.opacity(0.45), in: .circle)
                .overlay {
                    Circle().strokeBorder(.white.opacity(0.16), lineWidth: 0.5)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Dragging

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard !isExpanded else { return }
                if !isDragging { isDragging = true }
                dragTranslation = value.translation
            }
            .onEnded { value in
                guard !isExpanded else { return }
                isDragging = false
                let target = CGPoint(
                    x: restingCenter.x + value.translation.width,
                    y: restingCenter.y + value.translation.height
                )
                position = clamp(target)
                dragTranslation = .zero
            }
    }
}
