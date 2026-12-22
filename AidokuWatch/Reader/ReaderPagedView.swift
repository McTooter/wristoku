import SwiftUI

/// Horizontal page navigation with tap zones and swipe.
struct ReaderPagedView: View {
    @ObservedObject var model: MangaReaderModel
    @EnvironmentObject private var settings: SettingsManager

    private var pageAnimation: Animation? {
        settings.settings.animatePageTransitions ? .easeOut(duration: 0.12) : nil
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if model.pages.indices.contains(model.currentPage) {
                    ReaderPageView(
                        page: model.pages[model.currentPage],
                        targetSize: geometry.size,
                        layout: .paged,
                        onNavigate: { delta in
                            let adjusted = model.isRTL ? -delta : delta
                            if adjusted > 0 {
                                model.goToNextPage()
                            } else {
                                model.goToPreviousPage()
                            }
                        },
                        onTap: { location in
                            model.handleTap(at: location.x, width: geometry.size.width)
                        },
                        onToggleControls: { model.showControls.toggle() },
                        onZoomChanged: { model.isZoomed = $0 }
                    )
                    .id("\(model.chapter.id)#\(model.currentPage)")
                    .transition(.opacity)
                }
            }
            .animation(pageAnimation, value: model.currentPage)
        }
    }
}
