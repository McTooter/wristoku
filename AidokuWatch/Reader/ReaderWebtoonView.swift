import SwiftUI

/// Continuous vertical reading (webtoon / long strips / text pages).
struct ReaderWebtoonView: View {
    @ObservedObject var model: MangaReaderModel

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(model.pages) { page in
                            ReaderPageView(
                                page: page,
                                targetSize: geometry.size,
                                layout: .webtoon,
                                onNavigate: { _ in },
                                onTap: { _ in },
                                onToggleControls: { model.showControls.toggle() },
                                onZoomChanged: { _ in }
                            )
                            .id(page.index)
                            .onAppear { model.pageBecameVisible(page.index) }
                        }
                    }
                }
                .id(model.chapter.id)
                .onChange(of: model.currentPage) { page in
                    guard model.autoAdvance else { return }
                    withAnimation(.linear(duration: 0.35)) {
                        proxy.scrollTo(page, anchor: .top)
                    }
                }
            }
        }
    }
}
