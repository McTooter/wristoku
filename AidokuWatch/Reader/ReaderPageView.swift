import SwiftUI
import UIKit

/// One manga page: image or text, with double-tap zoom, pinch zoom and pan.
/// In vertical (webtoon) layout it sizes itself to the screen width.
struct ReaderPageView: View {
    let page: ReaderPage
    let targetSize: CGSize
    let layout: ReaderLayout
    let onNavigate: (Int) -> Void
    let onTap: (CGPoint) -> Void
    let onToggleControls: () -> Void
    let onZoomChanged: (Bool) -> Void

    @EnvironmentObject private var settingsManager: SettingsManager
    @State private var image: UIImage?
    @State private var request: ImageRequest?
    @State private var failed = false
    @State private var reloadID = UUID()

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var lastTapTime = Date.distantPast
    @State private var lastTapLocation = CGPoint.zero
    @State private var pendingTap: DispatchWorkItem?

    var body: some View {
        Group {
            if layout == .webtoon {
                webtoonContent
                    .frame(width: targetSize.width)
                    .contentShape(Rectangle())
                    .onTapGesture { onToggleControls() }
            } else {
                pagedContent
                    .frame(width: targetSize.width, height: targetSize.height)
                    .clipped()
                    .contentShape(Rectangle())
                    .simultaneousGesture(pagedGesture)
            }
        }
        .onAppear(perform: load)
        .onDisappear {
            request?.cancel()
            pendingTap?.cancel()
        }
        .onChange(of: reloadID) { _ in load() }
    }

    // MARK: - Loading

    private func load() {
        request?.cancel()
        failed = false
        image = nil
        if case .text = page.resource { return }
        request = ImageCacheManager.shared.load(page.resource, targetSize: targetSize) { loaded in
            if let loaded = loaded {
                image = loaded
            } else {
                failed = true
            }
        }
    }

    // MARK: - Content

    @ViewBuilder private var webtoonContent: some View {
        if case .text(let text) = page.resource {
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if let image = image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: targetSize.width)
        } else if failed {
            VStack(spacing: 4) {
                Text("Page failed").font(.footnote)
                Button("Retry") { reloadID = UUID() }
            }
            .frame(width: targetSize.width, height: 120)
        } else {
            ProgressView()
                .frame(width: targetSize.width, height: 160)
        }
    }

    @ViewBuilder private var pagedContent: some View {
        ZStack {
            Color.black
            if case .text(let text) = page.resource {
                ScrollView {
                    Text(text)
                        .font(.body)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if let image = image {
                pagedImage(image)
                    .scaleEffect(scale)
                    .offset(offset)
            } else if failed {
                VStack(spacing: 6) {
                    Text("Page failed to load").font(.footnote).multilineTextAlignment(.center)
                    Button("Retry") { reloadID = UUID() }
                }
                .padding(8)
            } else {
                ProgressView()
            }
        }
    }

    @ViewBuilder private func pagedImage(_ image: UIImage) -> some View {
        switch settingsManager.settings.imageScaleMode {
        case .fitScreen:
            Image(uiImage: image).resizable().scaledToFit()
        case .original:
            Image(uiImage: image).resizable().scaledToFill()
        case .fitWidth:
            if image.size.height > image.size.width {
                ScrollView(.vertical, showsIndicators: false) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: targetSize.width)
                }
            } else {
                Image(uiImage: image).resizable().scaledToFit()
            }
        }
    }

    // MARK: - Gestures

    // watchOS has no pinch gesture and MagnificationGesture is unavailable
    // there. Zoom is driven by double tap; a single DragGesture handles pan
    // while zoomed, horizontal page swipes, and single/double taps.
    private var pagedGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                guard scale > 1 else { return }
                offset = clampedOffset(CGSize(width: lastOffset.width + drag.translation.width,
                                              height: lastOffset.height + drag.translation.height))
            }
            .onEnded { drag in
                handleDragEnded(drag)
            }
    }

    private func handleDragEnded(_ drag: DragGesture.Value) {
        let dx = drag.translation.width
        let dy = drag.translation.height

        if abs(dx) < 12 && abs(dy) < 12 {
            let now = Date()
            let isDoubleTap = now.timeIntervalSince(lastTapTime) < 0.35
                && abs(drag.location.x - lastTapLocation.x) < 30
                && abs(drag.location.y - lastTapLocation.y) < 30
            if isDoubleTap {
                pendingTap?.cancel()
                pendingTap = nil
                lastTapTime = .distantPast
                toggleZoom()
                return
            }
            lastTapTime = now
            lastTapLocation = drag.location
            if scale > 1 {
                lastOffset = clampedOffset(offset)
                offset = lastOffset
                return
            }
            let tap = DispatchWorkItem { onTap(drag.location) }
            pendingTap?.cancel()
            pendingTap = tap
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: tap)
            return
        }

        if scale > 1 {
            lastOffset = clampedOffset(offset)
            offset = lastOffset
        } else if abs(dx) > 30 && abs(dx) > abs(dy) {
            onNavigate(dx < 0 ? 1 : -1)
        }
    }

    private func toggleZoom() {
        guard settingsManager.settings.doubleTapZoom else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            if scale > 1 {
                scale = 1
                lastScale = 1
                offset = .zero
                lastOffset = .zero
                onZoomChanged(false)
            } else {
                scale = 2
                lastScale = 2
                onZoomChanged(true)
            }
        }
    }

    private func clampedOffset(_ proposed: CGSize) -> CGSize {
        let maxX = max(0, (targetSize.width * scale - targetSize.width) / 2)
        let maxY = max(0, (targetSize.height * scale - targetSize.height) / 2)
        return CGSize(width: min(max(-maxX, proposed.width), maxX),
                      height: min(max(-maxY, proposed.height), maxY))
    }
}
